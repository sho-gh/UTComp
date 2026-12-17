//-----------------------------------------------------------
//
//-----------------------------------------------------------
class NewNet_FlakCannon extends UTComp_FlakCannon
    HideDropDown
	CacheExempt;

// Catch-up caps for primary and alt. NewNet_FlakFire's and NewNet_FlakAltFire's
// MAX_PROJECTILE_FUDGE must equal them.
const MAX_PROJECTILE_FUDGE = 0.275;
const MAX_PROJECTILE_FUDGE_ALT = 0.275;

struct ReplicatedRotator
{
    var int Yaw;
    var int Pitch;
};

struct ReplicatedVector
{
    var float X;
    var float Y;
    var float Z;
};

var TimeStamp_Pawn T;
var MutUTComp M;

var rotator RandSeed[9];
var int RandIndex;
var float lastDT;

// A NewNet shot the server's refire timer is holding back, see ServerStartFire
var bool bNewNetDelayed;
var byte DelayedMode;
var float DelayStamp;


replication
{
    reliable if(Role < Role_Authority)
        NewNet_ServerStartFire, NewNet_OldServerStartFire;
    unreliable if(Role == Role_Authority && bNetOwner)
        RandSeed;
}

function DisableNet()
{
    NewNet_FlakFire(FireMode[0]).bUseEnhancedNetCode = false;
    NewNet_FlakFire(FireMode[0]).PingDT = 0.00;
    NewNet_FlakAltFire(FireMode[1]).bUseEnhancedNetCode = false;
    NewNet_FlakAltFire(FireMode[1]).PingDT = 0.00;
    ClearClientAim();
}

// Forgets the aim and position a client sent for a shot that hasn't fired
function ClearClientAim()
{
    ClearModeAim(0);
    ClearModeAim(1);
}

// The same for one fire mode. A request for one mode must not clear a shot of the
// other mode that the server has accepted but not fired yet.
function ClearModeAim(byte Mode)
{
    if(bNewNetDelayed && DelayedMode == Mode)
        bNewNetDelayed = false;
    if(Mode == 0)
    {
        NewNet_FlakFire(FireMode[0]).bUseReplicatedInfo = false;
        NewNet_FlakFire(FireMode[0]).bUseReplicatedRot = false;
    }
    else
    {
        NewNet_FlakAltFire(FireMode[1]).bUseReplicatedInfo = false;
        NewNet_FlakAltFire(FireMode[1]).bUseReplicatedRot = false;
    }
}

// A weapon that changes hands must not fire its new owner's first shot from what
// the last owner's client sent
simulated function BringUp(optional Weapon PrevWeapon)
{
    if(Role == ROLE_Authority)
        ClearClientAim();
    Super.BringUp(PrevWeapon);
}

// The engine starts a held-back shot through here (AWeapon::TickAuthoritative) once
// the refire timer allows. A NewNet shot keeps what its client sent, and its catch-up
// grows by the time it waited, so it still starts from when the client fired.
// From WSUTComp (Calypto), GPLv3.
function ServerStartFire(byte Mode)
{
    local float DueTime;

    DueTime = FireMode[Mode].NextFireTime;
    Super.ServerStartFire(Mode);

    if(bNewNetDelayed && Mode == DelayedMode && !FireMode[Mode].bServerDelayStartFire)
    {
        bNewNetDelayed = false;
        if(NewNet_FlakFire(FireMode[Mode])!=None)
            NewNet_FlakFire(FireMode[Mode]).PingDT = FMin(NewNet_FlakFire(FireMode[Mode]).PingDT + M.ClientTimeStamp - DelayStamp, MAX_PROJECTILE_FUDGE);
        else if(NewNet_FlakAltFire(FireMode[Mode])!=None)
            NewNet_FlakAltFire(FireMode[Mode]).PingDT = FMin(NewNet_FlakAltFire(FireMode[Mode]).PingDT + M.ClientTimeStamp - DelayStamp, MAX_PROJECTILE_FUDGE_ALT);

        // StartFire moved the refire time to this tick. Keep the time the shot was
        // due, as a held stock weapon does, so a held-back shot doesn't push every
        // later shot back by up to a tick.
        if(FireMode[Mode].NextFireTime <= Level.TimeSeconds && DueTime <= Level.TimeSeconds)
            FireMode[Mode].NextFireTime = DueTime;
    }
}

// The client's last frame time, see NewNet_ClientStartFire
simulated function WeaponTick(float dt)
{
    lastDT = dt;
    Super.WeaponTick(dt);
}

//// client only ////
simulated event ClientStartFire(int Mode)
{
    if(Level.NetMode!=NM_Client || !class'BS_xPlayer'.static.UseNewNet())
        super.ClientStartFire(mode);
    else
        NewNet_ClientStartFire(mode);
}

simulated event NewNet_ClientStartFire(int Mode)
{
    local ReplicatedRotator R;
    local ReplicatedVector V;
    local vector Start;
    local float stamp;
    local float DueTime;

    if ( Pawn(Owner).Controller.IsInState('GameEnded') || Pawn(Owner).Controller.IsInState('RoundEnded') )
        return;
    if (Role < ROLE_Authority)
    {
        DueTime = FireMode[Mode].NextFireTime;
        if (AltReadyToFire(Mode) && StartFire(Mode) )
        {
            // Each shot stops the mode (the fire classes' PlayFiring), and holding fire
            // starts it again in the first frame the next shot is due. StartFire moves
            // the refire time to that frame; keep the time it was due instead, as a
            // held stock weapon does. A later start (a new click) keeps StartFire's time.
            if(FireMode[Mode].NextFireTime <= Level.TimeSeconds
                && DueTime <= Level.TimeSeconds && Level.TimeSeconds - DueTime <= lastDT)
                FireMode[Mode].NextFireTime = DueTime;

            if(!ReadyToFire(Mode))
            {
                if(T==None)
                    foreach DynamicActors(class'TimeStamp_Pawn', T)
                         break;
                Stamp = T.TimeStamp;
                NewNet_OldServerStartFire(Mode,Stamp, T.dt);
                return;
            }
            if(T==None)
                foreach DynamicActors(class'TimeStamp_Pawn', T)
                     break;
            if(NewNet_FlakAltFire(FireMode[Mode])!=None)
                NewNet_FlakAltFire(FireMode[Mode]).DoInstantFireEffect();
            else if(NewNet_FlakFire(FireMode[Mode])!=None)
                NewNet_FlakFire(FireMode[Mode]).DoInstantFireEffect();
            R.Pitch = Pawn(Owner).Controller.Rotation.Pitch;
            R.Yaw = Pawn(Owner).Controller.Rotation.Yaw;
            STart=Pawn(Owner).Location + Pawn(Owner).EyePosition();

            V.X = Start.X;
            V.Y = Start.Y;
            V.Z = Start.Z;

            NewNet_ServerStartFire(mode, T.TimeStamp, T.Dt, R, V);
        }
    }
    else
    {
        StartFire(Mode);
    }
}

// Whether the client can start a shot of this mode now. Besides ReadyToFire, it waits
// until the other mode's refire time has passed: StartFire would accept the start
// but fire it at that time, and the start must reach the server with the aim of the
// moment the shot fires (otherwise it went as NewNet_OldServerStartFire, without
// aim, and a held alt-fire after a primary shot kept the server's aim).
// The old 0.015 s margin is gone: it made every NewNet shot 15 ms late, since each
// shot restarts. A start that reaches the server early is held back there and keeps
// its aim and timing (ServerStartFire).
simulated function bool AltReadyToFire(int Mode)
{
    local int alt;

    if(!ReadyToFire(Mode))
        return false;

    if ( Mode == 0 )
        alt = 1;
    else
        alt = 0;

    if ( FireMode[alt].bModeExclusive
        && FireMode[alt].NextFireTime > Level.TimeSeconds + FireMode[Mode].PreFireTime )
    {
        return false;
    }

	return true;
}

function NewNet_ServerStartFire(byte Mode, byte ClientTimeStamp, float dt, ReplicatedRotator R, ReplicatedVector V)
{
    local float ClientLag; // uncapped PingDT, for the Push Grace check (IsReasonableFireStart)

    if(M==None)
        foreach DynamicActors(class'MutUTComp', M)
	        break;

    if ( (Instigator != None) && (Instigator.Weapon != self) )
	{
		if ( Instigator.Weapon == None )
			Instigator.ServerChangedWeapon(None,self);
		else
			Instigator.Weapon.SynchronizeWeapon(self);
		return;
	}


    ClientLag = M.ClientTimeStamp - M.GetStamp(ClientTimeStamp)-DT + 0.5*M.AverDT;
    if(NewNet_FlakFire(FireMode[Mode])!=None)
    {
        NewNet_FlakFire(FireMode[Mode]).PingDT = FMin(ClientLag, MAX_PROJECTILE_FUDGE);
        NewNet_FlakFire(FireMode[Mode]).bUseEnhancedNetCode = true;
    }
    else if(NewNet_FlakAltFire(FireMode[Mode])!=None)
    {
        NewNet_FlakAltFire(FireMode[Mode]).PingDT = FMin(ClientLag, MAX_PROJECTILE_FUDGE_ALT);
        NewNet_FlakAltFire(FireMode[Mode]).bUseEnhancedNetCode = true;
    }

    // Saved before the refire test, so a shot the server holds back keeps them too.
    // The aim is always the client's; its eye position only when it is believable.
    ClearModeAim(Mode);
    if(NewNet_FlakFire(FireMode[Mode])!=None)
    {
        NewNet_FlakFire(FireMode[Mode]).SavedVec.X = V.X;
        NewNet_FlakFire(FireMode[Mode]).SavedVec.Y = V.Y;
        NewNet_FlakFire(FireMode[Mode]).SavedVec.Z = V.Z;
        NewNet_FlakFire(FireMode[Mode]).SavedRot.Yaw = R.Yaw;
        NewNet_FlakFire(FireMode[Mode]).SavedRot.Pitch = R.Pitch;
        NewNet_FlakFire(FireMode[Mode]).bUseReplicatedInfo=M.IsReasonableFireStart(Pawn(Owner), NewNet_FlakFire(FireMode[Mode]).SavedVec, ClientLag);
        NewNet_FlakFire(FireMode[Mode]).bUseReplicatedRot=true;
    }
    else if(NewNet_FlakAltFire(FireMode[Mode])!=None)
    {
        NewNet_FlakAltFire(FireMode[Mode]).SavedVec.X = V.X;
        NewNet_FlakAltFire(FireMode[Mode]).SavedVec.Y = V.Y;
        NewNet_FlakAltFire(FireMode[Mode]).SavedVec.Z = V.Z;
        NewNet_FlakAltFire(FireMode[Mode]).SavedRot.Yaw = R.Yaw;
        NewNet_FlakAltFire(FireMode[Mode]).SavedRot.Pitch = R.Pitch;
        NewNet_FlakAltFire(FireMode[Mode]).bUseReplicatedInfo=M.IsReasonableFireStart(Pawn(Owner), NewNet_FlakAltFire(FireMode[Mode]).SavedVec, ClientLag);
        NewNet_FlakAltFire(FireMode[Mode]).bUseReplicatedRot=true;
    }

    if ( (FireMode[Mode].NextFireTime <= Level.TimeSeconds + FireMode[Mode].PreFireTime)
		&& StartFire(Mode) )
    {
        FireMode[Mode].ServerStartFireTime = Level.TimeSeconds;
        FireMode[Mode].bServerDelayStartFire = false;
    }
    else if ( FireMode[Mode].AllowFire() )
    {
        FireMode[Mode].bServerDelayStartFire = true;
        bNewNetDelayed = true;
        DelayedMode = Mode;
        DelayStamp = M.ClientTimeStamp;
	}
	else
	{
		ClearModeAim(Mode);
		ClientForceAmmoUpdate(Mode, AmmoAmount(Mode));
	}
}

function SendNewRandSeed()
{
    local rotator R;
    local int i;
    local float Spread;
    Spread = class'NewNet_FlakFire'.default.Spread;
    for(i=0; i<ArrayCount(RandSeed); i++)
    {
        R.Yaw = Spread * (FRand()-0.5);
        R.Pitch = Spread * (FRand()-0.5);
        R.Roll = Spread * (FRand()-0.5);

        RandSeed[i]=R;
    }
    RandIndex=0;
}

simulated function rotator GetRandRot()
{
    if(RandIndex > 8)
    {
        RandIndex = 0;
    }
    RandIndex++;
    return RandSeed[RandIndex-1];
}

simulated event PostNetBeginPlay()
{
    super.PostNetBeginPlay();
    SendNewRandSeed();
}

function NewNet_OldServerStartFire(byte Mode, byte ClientTimeStamp, float dt)
{
    if(M==None)
        foreach DynamicActors(class'MutUTComp', M)
	        break;

    if(NewNet_FlakFire(FireMode[Mode])!=None)
    {
        NewNet_FlakFire(FireMode[Mode]).PingDT = FMin(M.ClientTimeStamp - M.GetStamp(ClientTimeStamp)-DT + 0.5*M.AverDT, MAX_PROJECTILE_FUDGE);
        NewNet_FlakFire(FireMode[Mode]).bUseEnhancedNetCode = true;
    }
    else if(NewNet_FlakAltFire(FireMode[Mode])!=None)
    {
        NewNet_FlakAltFire(FireMode[Mode]).PingDT = FMin(M.ClientTimeStamp - M.GetStamp(ClientTimeStamp)-DT + 0.5*M.AverDT, MAX_PROJECTILE_FUDGE_ALT);
        NewNet_FlakAltFire(FireMode[Mode]).bUseEnhancedNetCode = true;
    }

    ClearModeAim(Mode);
    ServerStartFire(mode);
}

defaultproperties
{
	FireModeClass(0)=Class'UTCompvBoM.NewNet_FlakFire'
	FireModeClass(1)=Class'UTCompvBoM.NewNet_FlakAltFire'
	PickupClass=Class'UTCompvBoM.NewNet_FlakCannonPickup'
}
