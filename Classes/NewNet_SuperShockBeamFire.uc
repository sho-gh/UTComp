class NewNet_SuperShockBeamFire extends UTComp_SuperShockBeamFire;

var bool bUseReplicatedInfo; // fire from the eye position the client sent (savedVec)
var bool bUseReplicatedRot;  // fire along the aim the client sent (savedRot)
var rotator savedRot;
var vector savedVec;

var float PingDT;
var bool bSkipNextEffect;
var bool bUseEnhancedNetCode;
var bool bBelievesHit;
var Actor BelievedHitActor;
var vector BelievedHitLocation;
var float averdt;
var bool bFirstGo;

// Netcode debug log (see ReportShot): the shot being fired
var byte LogStamp;                    // the time stamp its client sent
var float LogHeldBack;                // how long the server held it back (game seconds)
var bool bLogClientAim, bLogClientEye; // fired along the client's aim, from the client's eye

// A hit beyond the first player of a pass-through beam, see TracePassThrough
struct PassHit
{
    var Actor Other;
    var vector HitLocation;      // on the rewound copy
    var vector PawnHitLocation;  // moved onto the real player
};

// Most actors one pass-through beam can hit after the first (a safety limit)
const MAX_PASS_THROUGH_HITS = 8;

// Whether a hit at PawnHitLocation (on the real player, not the rewound copy) is a
// headshot
function bool IsHeadShotHit(Pawn P, vector PawnHitLocation, vector X)
{
    local float Dist;

    return P.IsHeadShot(PawnHitLocation, X, 1.0) || P.GetClosestBone(PawnHitLocation, X, Dist, 'head', HeadShotRadius) == 'head';
}

// Follows a pass-through beam beyond FirstHit, with the collision copies rewound by
// RewindDT (the rewind the first hit was found at), and collects what it hits. Each
// player's copy is switched off once the beam has gone through it. The beam stops at
// the first thing that isn't a player, or at a pawn the netcode doesn't rewind;
// BeamEnd and BeamEndNormal say where.
// The stock TracePart did this after the rewind was undone, so the players behind
// the first were hit where they are now, not where the shooter saw them.
function TracePassThrough(vector Start, vector End, Pawn FirstHit, float RewindDT,
    out array<PassHit> Hits, out vector BeamEnd, out vector BeamEndNormal)
{
    local Actor Other;
    local vector HL, HN, PHL;
    local Pawn LastHit;
    local PawnCollisionCopy PCC;
    local int n;

    // The believed-hit search may have left the copies at another rewind
    TimeTravel(RewindDT);
    LastHit = FirstHit;
    BeamEnd = End;
    BeamEndNormal = vect(0,0,0);

    for (n = 0; n < MAX_PASS_THROUGH_HITS; n++)
    {
        // A pawn the netcode doesn't rewind (an empty vehicle, a turret) is hit
        // itself, not through a copy, and a trace from its surface would hit it
        // again: the beam stops there
        if (!class'MutUTComp'.static.IsPredicted(LastHit))
        {
            BeamEnd = Start;
            return;
        }

        // Don't hit the copy of the player the beam has just gone through
        for (PCC = NewNet_SuperShockRifle(Weapon).M.PCC; PCC != None; PCC = PCC.Next)
            if (PCC.CopiedPawn == LastHit)
                PCC.TurnOffCollision();

        Other = DoTimeTravelTrace(HL, HN, End, Start);
        if (Other == None)
        {
            // Nothing more within the beam's range: it is drawn to its full length
            BeamEnd = End;
            BeamEndNormal = vect(0,0,0);
            return;
        }

        if (Other.IsA('PawnCollisionCopy'))
        {
            PHL = HL + PawnCollisionCopy(Other).CopiedPawn.Location - Other.Location;
            Other = PawnCollisionCopy(Other).CopiedPawn;
        }
        else
            PHL = HL;

        BeamEnd = HL;
        if (Other.bWorldGeometry)
        {
            BeamEndNormal = HN;
            return;
        }
        if (Other == Instigator || HL == Start)
            return;

        Hits.Length = Hits.Length + 1;
        Hits[Hits.Length-1].Other = Other;
        Hits[Hits.Length-1].HitLocation = HL;
        Hits[Hits.Length-1].PawnHitLocation = PHL;

        if (Pawn(Other) == None)
            return;
        LastHit = Pawn(Other);
        Start = HL;
    }
}

// Damages one actor behind the first player hit by a pass-through beam, with the
// same damage and headshot test as the first
function DamagePassThroughHit(PassHit H, vector X)
{
    local int Damage;

    if (H.Other == None || H.Other.bDeleteMe)
        return;

    Damage = DamageMin;
    if ( (DamageMin != DamageMax) && (FRand() > 0.5) )
        Damage += Rand(1 + DamageMax - DamageMin);
    Damage = Damage * DamageAtten;

    if ((Pawn(H.Other) != None) && IsHeadShotHit(Pawn(H.Other), H.PawnHitLocation, X))
        H.Other.TakeDamage(Damage, Instigator, H.PawnHitLocation, Momentum*X, DamageTypeHeadShot);
    else
        H.Other.TakeDamage(Damage, Instigator, H.PawnHitLocation, Momentum*X, DamageType);
}

// Netcode debug log (see UTComp_NetcodeLog): reports a shot the server has just
// checked to the server's log (MutUTComp.NetcodeLog), to the shooter if they log,
// and to each player it hit if they log. DoTrace calls it once the copies are no
// longer rewound. Start and X: where the beam started and its direction; Other:
// what the check hit first; HitLocation: where, on its rewound copy;
// PawnHitLocation: the same spot moved onto the real player; UsedDT: the rewind
// the hit was found at; Extra: what was hit behind the first. A dead body is hit
// like a player but counts as no player. Nothing is done for bots, or when nobody
// logs.
function ReportShot(vector Start, vector X, Actor Other, vector HitLocation, vector PawnHitLocation, float UsedDT, array<PassHit> Extra)
{
    local MutUTComp M;
    local UTComp_NetcodeLog L;
    local PlayerController PC;
    local BS_xPlayer Shooter, V;
    local PlayerReplicationInfo PRI, TargetPRI;
    local array<Pawn> Hits;
    local array<int> HitGhost;
    local array<vector> HitSpot;
    local array<byte> HitCover;
    local PawnCollisionCopy PCC;
    local bool bAnyVictimLogs, bBelievedFound, bHitPlayer, bCover, bCapped;
    local int i, n, PingMs, Loss, MaxGhost, NetSpeed;
    local float TD;
    local vector D, Flat, Off;
    local string Behind, BehindForPlayer, Line;
    local byte Problems;
    local UTComp_NetcodeLog.ShotFacts F;

    if (Instigator == None)
        return;
    PC = PlayerController(Instigator.Controller);
    PRI = Instigator.PlayerReplicationInfo;
    if (PC == None || PRI == None)
        return;
    M = NewNet_SuperShockRifle(Weapon).M;
    if (M != None)
        L = M.NetcodeLog;
    Shooter = BS_xPlayer(PC);

    // The players (and dead bodies) hit: the first, then the ones behind it. Ghost:
    // how far the player really was from where their rewound copy was hit; spot:
    // where on the real player.
    if (Pawn(Other) != None && Other != Instigator)
    {
        Hits[0] = Pawn(Other);
        HitGhost[0] = int(VSize(PawnHitLocation - HitLocation));
        HitSpot[0] = PawnHitLocation;
    }
    for (i = 0; i < Extra.Length; i++)
    {
        if (Pawn(Extra[i].Other) == None)
            continue;
        n = Hits.Length;
        Hits[n] = Pawn(Extra[i].Other);
        HitGhost[n] = int(VSize(Extra[i].PawnHitLocation - Extra[i].HitLocation));
        HitSpot[n] = Extra[i].PawnHitLocation;
    }
    for (i = 0; i < Hits.Length; i++)
    {
        V = BS_xPlayer(Hits[i].Controller);
        if (V != None && V.bNetcodeLogOn)
            bAnyVictimLogs = true;
    }
    if (L == None && (Shooter == None || !Shooter.bNetcodeLogOn) && !bAnyVictimLogs)
        return;

    // Behind cover, where they really are: none of the spot hit, their middle and
    // their eyes can be seen from where the beam started. (Middle and eyes alone
    // flagged players who showed only a shoulder round a corner.)
    for (i = 0; i < Hits.Length; i++)
    {
        HitCover[i] = 0;
        if (Hits[i] == BelievedHitActor)
            bBelievedFound = true;
        if (!class'UTComp_NetcodeLog'.static.IsDeadBody(Hits[i]))
        {
            bHitPlayer = true;
            if (!Weapon.FastTrace(HitSpot[i], Start) && !Weapon.FastTrace(Hits[i].Location, Start)
                && !Weapon.FastTrace(Hits[i].Location + Hits[i].EyePosition(), Start))
            {
                HitCover[i] = 1;
                bCover = true;
            }
            MaxGhost = Max(MaxGhost, HitGhost[i]);
        }
        if (i > 0)
        {
            if (Behind != "")
                Behind = Behind $ ",";
            Behind = Behind $ class'UTComp_NetcodeLog'.static.BehindText(Hits[i], HitGhost[i], HitCover[i] != 0);
            if (BehindForPlayer != "")
                BehindForPlayer = BehindForPlayer $ ",";
            BehindForPlayer = BehindForPlayer $ class'UTComp_NetcodeLog'.static.BehindText(Hits[i], HitGhost[i], HitCover[i] != 0, true);
        }
    }

    if (M != None)
        bCapped = PingDT > M.RewindLimit();

    // The player the shooter saw hit but the check missed: their own ping and packet
    // loss, and where the beam passed them, with their copy rewound as far as the
    // shooter's ping: how far from their middle; sideways and above (+) or below (-)
    // it where the beam came closest to their upright axis; their size then
    // (crouched or not), and whether they were in the air
    F.MissedBy = -1;
    if (bLogClientAim && bBelievesHit && !bBelievedFound && Pawn(BelievedHitActor) != None)
    {
        TargetPRI = Pawn(BelievedHitActor).PlayerReplicationInfo;
        if (M != None)
            for (PCC = M.PCC; PCC != None; PCC = PCC.Next)
                if (PCC.CopiedPawn == BelievedHitActor)
                {
                    PCC.TimeTravelPawn(PingDT);
                    D = PCC.Location - Start;
                    F.MissedBy = int(VSize(D - (D dot X) * X));
                    Flat = X;
                    Flat.Z = 0;
                    if ((Flat dot Flat) > 0.0001)
                    {
                        Off = ((D dot Flat) / (Flat dot Flat)) * X - D;
                        F.MissSide = int(Sqrt(Off.X * Off.X + Off.Y * Off.Y));
                        F.MissHeight = int(Off.Z);
                    }
                    else
                        F.MissSide = F.MissedBy; // straight up or down
                    F.TargetRadius = int(PCC.CollisionRadius);
                    F.TargetHeight = int(PCC.CollisionHeight);
                    F.bTargetInAir = PCC.bTravelInAir;
                    PCC.TurnOffCollision();
                    break;
                }
    }

    // A believed hit with no actor is a hit on a dead body on the shooter's screen:
    // the shooter's game can't name a torn-off body to the server
    Problems = class'UTComp_NetcodeLog'.static.ShotProblems(bLogClientAim, bBelievesHit && BelievedHitActor != None,
        bBelievedFound, bHitPlayer, bCapped, bCover);

    // The rewind is in game time, which runs Level.TimeDilation times as fast as real time
    TD = FMax(Level.TimeDilation, 0.01);
    PingMs = 4 * PRI.Ping;
    Loss = PRI.PacketLoss;
    F.Stamp = LogStamp;
    F.PingMs = PingMs;
    F.Loss = Loss;
    F.RewindMs = class'UTComp_NetcodeLog'.static.MsOf(UsedDT / TD);
    F.RetryMs = class'UTComp_NetcodeLog'.static.MsOf((UsedDT - PingDT) / TD);
    F.HeldMs = class'UTComp_NetcodeLog'.static.MsOf(LogHeldBack / TD);
    F.bClientAim = bLogClientAim;
    F.bClientEye = bLogClientEye;
    F.bBelievesHit = bBelievesHit;
    F.Believed = BelievedHitActor;
    F.Hit = Other;
    F.Ghost = int(VSize(PawnHitLocation - HitLocation));
    F.bCover = Hits.Length > 0 && Hits[0] == Other && HitCover[0] != 0;
    F.TargetPingMs = -1;
    if (TargetPRI != None)
    {
        F.TargetPingMs = 4 * TargetPRI.Ping;
        F.TargetLoss = TargetPRI.PacketLoss;
    }
    F.Behind = Behind;
    F.BehindForPlayer = BehindForPlayer;
    F.Problems = Problems;
    Line = class'UTComp_NetcodeLog'.static.ShotLine(Level, PRI, F);

    if (L != None)
    {
        if (PC.Player != None)
            NetSpeed = PC.Player.CurrentNetSpeed; // the server's, capped at its maximum
        L.ServerShot(PRI, Problems, Line, bHitPlayer, PingMs, Loss, MaxGhost, NetSpeed);
    }
    if (Shooter != None && Shooter.bNetcodeLogOn)
        Shooter.ClientNetcodeVerdict(LogStamp, Problems, class'UTComp_NetcodeLog'.static.ShotLine(Level, PRI, F, true));
    for (i = 0; i < Hits.Length; i++)
    {
        V = BS_xPlayer(Hits[i].Controller);
        if (V != None && V.bNetcodeLogOn)
            V.ClientNetcodeHitBy(HitCover[i] != 0, class'UTComp_NetcodeLog'.static.HitByLine(Level, PRI, PingMs,
                class'UTComp_NetcodeLog'.static.MsOf(UsedDT / TD), HitCover[i] != 0));
    }
}

function PlayFiring()
{
   super.PlayFiring();

   if (Level.NetMode != NM_Client || !class'BS_xPlayer'.static.UseNewNet())
       return;
   if (!bSkipNextEffect)
       CheckFireEffect();
   else
   {
      bSkipNextEffect=false;
      Weapon.ClientStopFire(0);
   }
}

function CheckFireEffect()
{
   if(Level.NetMode == NM_Client && Instigator.IsLocallyControlled())
   {
       DoFireEffect();
   }
}

function DoTrace(Vector Start, Rotator Dir)
{
    local Vector X, End, HitLocation, HitNormal, RefNormal;
    local Actor Other;
    local int Damage;
    local bool bDoReflect;
    local int ReflectNum;
    local vector PawnHitLocation;
    local Pawn HeadShotPawn;
    local actor AltOther;
	local vector AltHitlocation,altHitNormal,altPawnHitLocation;
	local float f;
    local float UsedDT;            // the rewind the chosen hit was found at
    local array<PassHit> Extra;    // players behind the first, see TracePassThrough
    local bool bPassedThrough;
    local vector BeamEnd, BeamEndNormal, SegStart;
    local int i;

//	local vector ShockLoc;

    if(!bUseEnhancedNetCode)
    {
        super.DoTrace(Start,Dir);
        return;
    }

	MaxRange();

    ReflectNum = 0;

    while (true)
    {
        TimeTravel(pingDT);
        UsedDT = PingDT;
        bDoReflect = false;
        X = class'NewNet_Aim'.static.AimVector(Dir); // exact, not the 3369 table
        End = Start + TraceRange * X;

        if(PingDT <=0.0)
            Other = Weapon.Trace(HitLocation,HitNormal,End,Start,true);
        else
            Other = DoTimeTravelTrace(HitLocation, HitNormal, End, Start);

        if(Other!=None && Other.IsA('PawnCollisionCopy'))
        {
             PawnHitLocation = HitLocation + PawnCollisionCopy(Other).CopiedPawn.Location - Other.Location;
             Other=PawnCollisionCopy(Other).CopiedPawn;
        }
        else
        {
            PawnHitLocation = HitLocation;
        }

        // A believed hit with no actor is a hit on a dead body on the shooter's
        // screen (a torn-off body can't be named to the server): no player to look
        // for. Looking for "None" would look for a rewind where the beam hits
        // nothing at all, and could drop a real hit on a player.
        if(bFirstGo && bBelievesHit && BelievedHitActor != None && Other != BelievedHitActor)
        {

            if(ReflectNum==0)
            {
                f = 0.01;
                while(abs(f) < (0.04 + 2.0*AverDT))
                {

                    TimeTravel(PingDT-f);
                    if((PingDT-f) <=0.0)
                          AltOther = Weapon.Trace(AltHitLocation,AltHitNormal,End,Start,true);
                    else
                          AltOther = DoTimeTravelTrace(AltHitLocation, AltHitNormal, End, Start);

                    if(AltOther!=None && AltOther.IsA('PawnCollisionCopy'))
                    {
                         AltPawnHitLocation = AltHitLocation + PawnCollisionCopy(AltOther).CopiedPawn.Location - AltOther.Location;
                         AltOther=PawnCollisionCopy(AltOther).CopiedPawn;
                    }
                    else
                         AltPawnHitLocation=AltHitLocation;

                    if(altOther == BelievedHitACtor)
                    {
                    //   Log("Fixed At"@f@"with max"@(0.04 + 2.0*AverDT));
                       Other=altOther;
                       PawnHitLocation=AltPawnHitLocation;
                       HitLocation=AltHitLocation;
                       UsedDT = PingDT-f;
                       f=10.0;
                    }
                    if(f > 0.00)
                        f = -1.0*f;
                    else
                        f = -1.0*f+0.01;
                }
              //  if(abs(f)<9.0)
                //   log("Failed to fix");
            }
        }
        else if(bFirstGo && !bBelievesHit && Other!=None && (Other.IsA('xpawn') || Other.IsA('Vehicle')))
        {
            if(ReflectNum==0)
            {
                f = 0.01;
                while(abs(f) < (0.04 + 2.0*AverDT))
                {
                    AltOther=None;
                    TimeTravel(PingDT-f);
                    if((PingDT-f) <=0.0)
                          AltOther = Weapon.Trace(AltHitLocation,AltHitNormal,End,Start,true);
                    else
                          AltOther = DoTimeTravelTrace(AltHitLocation, AltHitNormal, End, Start);

                    if(AltOther!=None && AltOther.IsA('PawnCollisionCopy'))
                    {
                         AltPawnHitLocation = AltHitLocation + PawnCollisionCopy(AltOther).CopiedPawn.Location - AltOther.Location;
                         AltOther=PawnCollisionCopy(AltOther).CopiedPawn;
                    }
                    else
                         AltPawnHitLocation=AltHitLocation;

                    if(altOther == None || !(altOther.IsA('xpawn') || altOther.IsA('Vehicle')))
                    {
                     //  Log("Reverse Fixed At"@f);
                       Other=altOther;
                       PawnHitLocation=AltPawnHitLocation;
                       HitLocation=altHitLocation;
                       UsedDT = PingDT-f;
                       f=10.0;
                    }
                    if(f > 0.00)
                        f = -1.0*f;
                    else
                        f = -1.0*f+0.01;
                }
                //if(abs(f)<9.0)
                //   log("Failed to reverse fix");
            }
        }
        bFirstGo=false;

        // With pass-through on, follow the beam through the player it hit to the
        // players behind, while the copies are still rewound
        Extra.Length = 0;
        bPassedThrough = false;
        if (Pawn(Other) != None && Other != Instigator && AllowMultiHit())
        {
            bPassedThrough = true;
            TracePassThrough(HitLocation, End, Pawn(Other), UsedDT, Extra, BeamEnd, BeamEndNormal);
        }
        UnTimeTravel();

        if (ReflectNum == 0)
        {
            // PawnHitLocation is HitLocation moved from the rewound copy onto the player
            ReportShot(Start, X, Other, HitLocation, PawnHitLocation, UsedDT, Extra);
            LogHeldBack = 0;
        }

        if ( Other != None && (Other != Instigator || ReflectNum > 0) )
        {
            if (bReflective && Other.IsA('xPawn') && xPawn(Other).CheckReflect(PawnHitLocation, RefNormal, DamageMin*0.25))
            {
                bDoReflect = true;
                HitNormal = Vect(0,0,0);
            }
            else if ( !Other.bWorldGeometry )
            {
				Damage = DamageMin;
				if ( (DamageMin != DamageMax) && (FRand() > 0.5) )
					Damage += Rand(1 + DamageMax - DamageMin);
                Damage = Damage * DamageAtten;

				// Update hit effect except for pawns (blood) other than vehicles.
               	if ( Other.IsA('Vehicle') || (!Other.IsA('Pawn') && !Other.IsA('HitScanBlockingVolume')) )
					WeaponAttachment(Weapon.ThirdPersonActor).UpdateHit(Other, PawnHitLocation, HitNormal);

                if (HeadShotPawn != None)
                    HeadShotPawn.TakeDamage(Damage, Instigator, PawnHitLocation, Momentum*X, DamageTypeHeadShot);
                // The head test uses PawnHitLocation, the hit moved onto the real
                // player: HitLocation is on the rewound copy, which can be a body-width
                // away from the real player's head
                else if ((Pawn(Other) != None) && IsHeadShotHit(Pawn(Other), PawnHitLocation, X))
                    Other.TakeDamage(Damage, Instigator, PawnHitLocation, Momentum*X, DamageTypeHeadShot);
                else
                    Other.TakeDamage(Damage, Instigator, PawnHitLocation, Momentum*X, DamageType);

                // The players behind it, found at the same rewind
                for (i = 0; i < Extra.Length; i++)
                    DamagePassThroughHit(Extra[i], X);

                HitNormal = Vect(0,0,0);
            }
            else if ( WeaponAttachment(Weapon.ThirdPersonActor) != None )
				WeaponAttachment(Weapon.ThirdPersonActor).UpdateHit(Other,PawnHitLocation,HitNormal);
        }
        else
        {
            HitLocation = End;
            HitNormal = Vect(0,0,0);
			WeaponAttachment(Weapon.ThirdPersonActor).UpdateHit(Other,PawnHitLocation,HitNormal);
        }

        SpawnBeamEffect(Start, Dir, HitLocation, HitNormal, ReflectNum);

        // The beam beyond the first player, one segment per player. A ReflectNum
        // of 1 keeps each segment's start where it is: with an Instigator, players'
        // games would move it to the shooter's gun.
        if (bPassedThrough && !bDoReflect)
        {
            SegStart = HitLocation;
            for (i = 0; i < Extra.Length; i++)
            {
                SpawnBeamEffect(SegStart, Dir, Extra[i].HitLocation, vect(0,0,0), 1);
                SegStart = Extra[i].HitLocation;
            }
            if (BeamEnd != SegStart)
                SpawnBeamEffect(SegStart, Dir, BeamEnd, BeamEndNormal, 1);
        }

        if (bDoReflect && ++ReflectNum < 4)
        {
            //Log("reflecting off"@Other@Start@HitLocation);
            Start = HitLocation;
            Dir = Rotator(RefNormal); //Rotator( X - 2.0*RefNormal*(X dot RefNormal) );
        }
        else
        {
            break;
        }
    }

}

function DoInstantFireEffect()
{
   if (Level.NetMode == NM_Client && Instigator.IsLocallyControlled())
   {
       DoFireEffect();
       bSkipNextEffect=true;
   }
}

function DoFireEffect()
{
    local Vector StartTrace;
    local Rotator R, Aim;

    if(!bUseEnhancedNetCode && Level.NetMode != NM_Client)
    {
        super.DoFireEffect();
        return;
    }

    Instigator.MakeNoise(1.0);

    bLogClientAim = bUseReplicatedRot;
    bLogClientEye = bUseReplicatedRot && bUseReplicatedInfo;
    if(bUseReplicatedRot)
    {
        // The client's aim is always used; its eye position only if it passed
        // MutUTComp.IsReasonableFireStart
        if(bUseReplicatedInfo)
            StartTrace=savedVec;
        else
            StartTrace = Instigator.Location + Instigator.EyePosition();
        R=SavedRot;
        // Not for its aim: it warns the bot being shot at (InstantWarnTarget)
        AdjustAim(StartTrace, AimError);
        bUseReplicatedInfo=false;
        bUseReplicatedRot=false;
	}
    else
    {
        // the to-hit trace always starts right in front of the eye
        StartTrace = Instigator.Location + Instigator.EyePosition();
        // For a player at this machine's screen, the angle it shows (see NewNet_Aim)
        Aim = class'NewNet_Aim'.static.ScreenAim(Instigator.Controller, AdjustAim(StartTrace, AimError));
        // Without spread, exactly the aim: rotator(vector(Aim)) loses up to a unit
        if (Spread == 0)
            R = Aim;
        else
	        R = rotator(vector(Aim) + VRand()*FRand()*Spread);
    }
    if (Level.NetMode == NM_Client)
        DoClientTrace(StartTrace, R);
    else
        DoTrace(StartTrace, R);
}

// We need to do 2 traces. First, one that ignores the things which have already been copied
// and a second one that looks only for things that are copied
function Actor DoTimeTravelTrace(Out vector Hitlocation, out vector HitNormal, vector End, vector Start)
{
    local Actor Other;
    local bool bFoundPCC;
    local vector NewEnd, WorldHitNormal,WorldHitLocation;
    local vector PCCHitNormal,PCCHitLocation;
    local PawnCollisionCopy PCC, returnPCC;


    //First, lets set the extent of our trace.  End once we hit an actor which won't
    //be checked by an unlagged copy.
    foreach Weapon.TraceActors(class'Actor', Other,WorldHitLocation,WorldHitNormal,End,Start)
    {
       if((Other.bBlockActors || Other.bProjTarget || Other.bWorldGeometry) && !class'MutUTComp'.static.IsPredicted(Other))
       {
           break;
       }
       Other=None;
    }
    if(Other!=None)
        NewEnd=WorldHitlocation;
    else
        NewEnd=End;

    //Now, lets see if we run into any copies, we stop at the location
    //determined by the previous trace.
    foreach Weapon.TraceActors(class'PawnCollisionCopy', PCC, PCCHitLocation, PCCHitNormal, NewEnd,Start)
    {
        if(PCC!=None && PCC.CopiedPawn!=None && PCC.CopiedPawn!=Instigator)
        {
            bFoundPCC=True;
            returnPCC=PCC;
            break;
        }
    }

    // Give back the corresponding info depending on whether or not
    // we found a copy

    if(bFoundPCC)
    {
        HitLocation = PCCHitLocation;
        HitNormal = PCCHitNormal;
        return returnPCC;
    }
    else
    {
        HitLocation = WorldHitLocation;
        HitNormal = WorldHitNormal;
        return Other;
    }
}

function TimeTravel(float delta)
{
    local PawnCollisionCopy PCC;

    if(NewNet_SuperShockRifle(Weapon).M == none)
        foreach Weapon.DynamicActors(class'MutUTComp',NewNet_SuperShockRifle(Weapon).M)
            break;

    for(PCC = NewNet_SuperShockRifle(Weapon).M.PCC; PCC!=None; PCC=PCC.Next)
        PCC.TimeTravelPawn(Delta);
}

function UnTimeTravel()
{
    local PawnCollisionCopy PCC;
    //Now, lets turn off the old hits
    for(PCC = NewNet_SuperShockRifle(Weapon).M.PCC; PCC!=None; PCC=PCC.Next)
        PCC.TurnOffCollision();
}



simulated function DoClientTrace(Vector Start, Rotator Dir)
{
    local Vector X, End, HitLocation, HitNormal, RefNormal;
    local Actor Other;
    local bool bDoReflect;
    local int ReflectNum;

	MaxRange();

    ReflectNum = 0;
    while (true)
    {
        bDoReflect = false;
        X = class'NewNet_Aim'.static.AimVector(Dir); // exact, not the 3369 table
        End = Start + TraceRange * X;

        Other = Weapon.Trace(HitLocation, HitNormal, End, Start, true);

        // The shooter's own beam stops at the first thing it hits, player or wall,
        // whether or not pass-through is on (the server draws the rest of a
        // pass-through beam). With "&& AllowMultiHit()" here, turning pass-through
        // off would have drawn this beam through walls to its full range.
        if ( Other != None && (Other != Instigator || ReflectNum > 0) )
        {
            if (bReflective && Other.IsA('xPawn') && xPawn(Other).CheckReflect(HitLocation, RefNormal, DamageMin*0.25))
            {
                bDoReflect = true;
                HitNormal = Vect(0,0,0);
            }
            else if ( !Other.bWorldGeometry )
            {
				// Update hit effect except for pawns (blood) other than vehicles.
               	if ( WeaponAttachment(Weapon.ThirdPersonActor) != None && (Other.IsA('Vehicle') || (!Other.IsA('Pawn') && !Other.IsA('HitScanBlockingVolume'))) )
					WeaponAttachment(Weapon.ThirdPersonActor).UpdateHit(Other, HitLocation, HitNormal);

                HitNormal = Vect(0,0,0);
            }
            else if ( WeaponAttachment(Weapon.ThirdPersonActor) != None )
				WeaponAttachment(Weapon.ThirdPersonActor).UpdateHit(Other,HitLocation,HitNormal);
        }
        else
        {
            HitLocation = End;
            HitNormal = Vect(0,0,0);
			if ( WeaponAttachment(Weapon.ThirdPersonActor) != None )
				WeaponAttachment(Weapon.ThirdPersonActor).UpdateHit(Other,HitLocation,HitNormal);
        }

        SpawnClientBeamEffect(Start, Dir, HitLocation, HitNormal, ReflectNum);

        if (bDoReflect && ++ReflectNum < 4)
        {
            //Log("reflecting off"@Other@Start@HitLocation);
            Start = HitLocation;
            Dir = Rotator(RefNormal); //Rotator( X - 2.0*RefNormal*(X dot RefNormal) );
        }
        else
        {
            break;
        }
    }
}

simulated function SpawnClientBeamEffect(Vector Start, Rotator Dir, Vector HitLocation, Vector HitNormal, int ReflectNum)
{
    NewNet_SuperShockRifle(Weapon).SpawnBeamEffect(HitLocation, HitNormal, Start, Dir, ReflectNum);
}

function SpawnBeamEffect(Vector Start, Rotator Dir, Vector HitLocation, Vector HitNormal, int ReflectNum)
{
    local ShockBeamEffect Beam;
    local bool bBlueTeam;

    // With no PRI or team, the same beam as in a game without teams.
    // From WSUTComp (Calypto), GPLv3.
    bBlueTeam = Instigator != None && Instigator.PlayerReplicationInfo != None
        && Instigator.PlayerReplicationInfo.Team != None
        && Instigator.PlayerReplicationInfo.Team.TeamIndex == 1;

    if (Weapon != None)
    {
        if(bUseEnhancedNetCode)
        {
            if ( bBlueTeam ) {
                Beam = Weapon.Spawn(class'NewNet_BlueSuperShockBeam', Weapon.Owner,, Start, Dir);
                if (Beam == none) return;
                Beam.CoilClass = class'NewNet_ShockBeamCoilBlue';
            } else {
                Beam = Weapon.Spawn(class'NewNet_SuperShockBeamEffect', Weapon.Owner,, Start, Dir);
                if (Beam == none) return;
                Beam.CoilClass = class'NewNet_ShockBeamCoilB';
            }
        }
        else
        {
            if ( bBlueTeam ) {
                Beam = Weapon.Spawn(Class'XWeapons.BlueSuperShockBeam',,, Start, Dir);
                Beam.CoilClass = class'ShockBeamCoilBlue';
            } else {
                Beam = Weapon.Spawn(Class'XWeapons.SuperShockBeamEffect',,, Start, Dir);
                Beam.CoilClass = class'ShockBeamCoilB';
            }
        }
    }

    if (Beam == none) return;

    if (ReflectNum != 0) Beam.Instigator = None; // prevents client side repositioning of beam start
    Beam.AimAt(HitLocation, HitNormal);
}

defaultproperties
{
	BeamEffectClass=None
}
