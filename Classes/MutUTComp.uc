class MutUTComp extends Mutator;

var config bool bEnableVoting;
var config bool bEnableBrightskinsVoting;
var config bool bEnableHitsoundsVoting;
var config bool bEnableWarmupVoting;
var config bool bEnableTeamOverlayVoting;
var config bool bEnableMapVoting;
var config bool bEnableGametypeVoting;
var config bool bEnableTimedOvertimeVoting;
var bool bEnableDoubleDamageVoting;
var bool bWarmupDisabled;
var config float VotingPercentRequired;
var config float VotingTimeLimit;

var config bool bEnableDoubleDamage;
var config byte EnableBrightSkinsMode;
var config bool bEnableClanSkins;
var config bool bEnableTeamOverlay;
var config byte EnableHitSoundsMode;
var config bool bEnableScoreboard;
var config bool bEnableWarmup;
var config float WarmupReadyPercentRequired;
var config bool bEnableWeaponStats;
var config bool bEnablePowerupStats;
var config bool bShowTeamScoresInServerBrowser;

var config byte ServerMaxPlayers;
var config bool bEnableAdvancedVotingOptions;
var config array<string> AlwaysUseThisMutator;

var config bool bEnableAutoDemoRec;
var config string AutoDemoRecMask;
var config byte EnableWarmupWeaponsMode;
var config int WarmupTime;
var config int WarmupHealth;

var config float InstaFireRate; // seconds between Instagib rifle (SSR) shots, 0.2 to 2.0

var config bool bForceMapVoteMatchPrefix;
var config bool bEnableTimedOvertime;
var config int TimedOverTimeLength;
var config int NumGrenadesOnSpawn;

var bool bDemoStarted;

var config bool bShieldFix;
var config bool  bAllowRestartVoteEvenIfMapVotingIsTurnedOff;

var config int MaxMultiDodges;

var config int MinNetSpeed;
var config int MaxNetSpeed;

// The most ping, in real seconds, the enhanced netcode's rewind makes up for:
// shooters with more ping are only compensated up to it. 0.3 to 1.0. The history
// each player keeps is this in game time (see RewindLimit), and at least 0.3 s of
// it: rockets and flak are moved ahead up to 0.275 s (MAX_PROJECTILE_FUDGE) and are
// checked against the history for that long. (Same name as WSUTComp's setting.)
var config float PawnCollisionHistoryLength;
// Push Grace: keep a NewNet shot's client fire start when a push its client hadn't
// seen yet explains the gap (see IsReasonableFireStart). (Same name as WSUTComp's
// setting.)
var config bool bPushedFireStartGrace;
// The slack covers the server's correction throttle (180/NetSpeed s), the tick before
// the correction is sent and a client frame. The cap bounds how far from the server's
// eye a claimed fire start may be. From WSUTComp (Calypto), GPLv3.
const PUSH_GRACE_SLACK = 0.05;
const PUSH_GRACE_MAX = 160.0;
// Whether Instagib rifle (SSR) beams pass through players and hit the ones behind
var config bool bSSRPassThrough;
// Gap, in units, kept between a falling player and a steep slope they slide on, so
// high FPS can't sink them into it (see UTComp_xPawn.ApplySlopeClearance). 0 = off,
// up to 1.0; 0.1 is the default, as in WSUTComp (tested with multi-dodge). (Same
// name as WSUTComp's setting.)
var config float SlopeClearance;
// Shortest time, in seconds, between two move updates a player sends to the server
// (see BS_xPlayer.MoveUpdateDelta). 0.011 (the default) is 3374-RC3's rule, about 90
// a second at any player count, as in WSUTComp. 0 = off: the stock 3369 rule, which
// halves the rate above 10 players. Same name as WSUTComp's setting, but 0 means off
// here.
var config float NetMoveDelta;
// Netcode debug log on this server (see UTComp_NetcodeLog): 0 = off, 1 = problems
// only, 2 = every shot. Files in UserLogs, one per map.
var config byte NetcodeDebugLog;
var UTComp_NetcodeLog NetcodeLog; // this map's, while it is on

// False in a new version's (new package's) section, which makes
// ImportServerSettings() copy the settings saved by the previous version.
var config bool bSettingsImported;

/* ----Known issues ----
   Mutant:  No Bskins/Forcemodel
   Invasion:  No Bskins/forcemodel on bots (but will on players), no warmup, no custom scoreboard
   Assault:  No Warmup (uses assaults native warmup)
   LMS: No custom scoreboard (original 1 to extend real buggy)
-------------------------- */

struct MapVotePair
{
    var string GametypeOptions;
    var string GametypeName;
};

var config array<MapVotePair> VotingGametype;

var UTComp_ServerReplicationInfo RepInfo;
var UTComp_OverlayUpdate OverlayClass;
var UTComp_VotingHandler VotingClass;
var UTComp_Warmup WarmupClass;
var bool bHasInteraction;

var string origcontroller;
var class<PlayerController> origcclass;

var float StampArray[256];
// Server ticks. A float stopped counting after 2^24 ticks (about 2.8 days at 70 ticks a
// second), which stopped the netcode. It is split with & and >>: UnrealScript's % only
// takes floats, so counter%256 had the same limit.
var int counter;
var controller countercontroller;

var string FriendlyVersionPrefix;
var string FriendlyVersionNumber;

/*    List Of Features to be completed(see utcomp_v2.txt for details)
========Not Started========
Extra Hud Clock
========In Progress========
Overtime
=========Completed=========
Scoreboard
Onjoin box
Voting
Optional Standard Server Compatibility
Force Models
BrightSkins
Autoscreenshot
Clanskins
Hitsounds
Weapon Stats
Client Console Commands
Spectator Console Commands
Powerup Stats
Various Server Settings
InGame Clock
Coaching
Team Overlay
Warmup
Autodemorec
Quick Map Restarts
Crosshair Factory
Colored Names
*/

//==========================
//  Begin Enhanced Netcode stuff
//==========================

var PawnCollisionCopy PCC;

var TimeStamp StampInfo;

var float AverDT;
// Seconds of play on this map. A float, like the engine's own clock (Level.TimeSeconds):
// both lose precision after about 3 days on one map, until the map changes.
var float ClientTimeStamp;

var array<float> DeltaHistory;
var bool bEnhancedNetCodeEnabledAtStartOfMap;

var config bool bEnableEnhancedNetCode;
var config bool bEnableEnhancedNetCodeVoting;

var FakeProjectileManager FPM;

const AVERDT_SEND_PERIOD = 4.00;
var float LastReplicatedAverDT;

var class<weapon> WeaponClasses[13];
var string WeaponClassNames[13];
var class<Weapon> ReplacedWeaponClasses[13];

var class<WeaponPickup> ReplacedWeaponPickupClasses[12];
var class<WeaponPickup> WeaponPickupClasses[12];
var string WeaponPickupClassNames[12];

var bool bDefaultWeaponsChanged;


//==========================
//  End Enhanced Netcode stuff
//==========================

function PreBeginPlay()
{
    // Before anything reads the player settings (see UTComp_ClientSettings.Init).
    if (Level.NetMode == NM_DedicatedServer)
        class'UTComp_ClientSettings'.default.bDedicatedServer = true;

    ImportServerSettings();

    SetupDD();
    ReplacePawnAndPC();
    SetupStats();
    SetupVoting();
    SetupColoredDeathMessages();
    StaticSaveConfig();
    bEnhancedNetCodeEnabledAtStartOfMap = bEnableEnhancedNetCode;

    super.PreBeginPlay();
}

// The settings are saved per package ([<Package>.MutUTComp]), so a new
// version would start from the defaults. The first time this package runs,
// copy the settings that the last version saved in this server's ini (see
// UTComp_ServerSettings). Delete both sections to go back to the defaults.
function ImportServerSettings()
{
    local UTComp_ServerSettings S;

    if (bSettingsImported)
        return;

    S = class'UTComp_ServerSettings'.static.Get();
    if (S.bSaved)
    {
        S.ApplyTo(self);
        Log("Copied the server settings saved by"@S.SavedByPackage@"from [ServerSettings UTComp_ServerSettings].", 'UTComp');
    }
    bSettingsImported = true;
    default.bSettingsImported = true;
    // PreBeginPlay saves them in this package's section.
}

function SetupDD()
{
}

function SetupColoredDeathMessages()
{
    if(Level.Game.DeathMessageClass==class'xGame.xDeathMessage')
        Level.Game.DeathMessageClass=class'UTCompvBoM.UTComp_xDeathMessage';
    else if(Level.Game.DeathMessageClass==Class'SkaarjPack.InvasionDeathMessage')
        Level.Game.DeathMessageClass=class'UTCompvBoM.UTComp_InvasionDeathMessage';
}

function ModifyPlayer(Pawn Other)
{
    local inventory inv;
    local int i;

    //Give all weps if its warmup
    if(WarmupClass!=None && (WarmupClass.bInWarmup==True || WarmupClass.bGivePlayerWeaponHack ))
    {
        switch(EnableWarmupWeaponsMode)
        {
        case 0: break;

        case 3:
            Other.CreateInventory("Onslaught.ONSGrenadeLauncher");
            Other.CreateInventory("Onslaught.ONSAVRiL");
            Other.CreateInventory("Onslaught.ONSMineLayer");
        case 2:
            Other.CreateInventory("XWeapons.SniperRifle");
            Other.CreateInventory("XWeapons.RocketLauncher");
            Other.CreateInventory("XWeapons.FlakCannon");
            Other.CreateInventory("XWeapons.MiniGun");
            Other.CreateInventory("XWeapons.LinkGun");
            Other.CreateInventory("XWeapons.ShockRifle");
            Other.CreateInventory("XWeapons.BioRifle");
            Other.CreateInventory("XWeapons.AssaultRifle");
            Other.CreateInventory("XWeapons.ShieldGun");
            break;

        case 1:
            if(!WarmupClass.bWeaponsChecked)
                WarmupClass.FindWhatWeaponsToGive();
            for(i=0; i<WarmupClass.sWeaponsToGive.Length; i++)
                Other.CreateInventory(WarmupClass.sWeaponsToGive[i]);
        }

        for(Inv=Other.Inventory; Inv!=None; Inv=Inv.Inventory)
	        if(Weapon(Inv)!=None)
	        {
                Weapon(Inv).SuperMaxOutAmmo();
	            Weapon(Inv).Loaded();
	        }
	    if (WarmupHealth!=0)
            Other.Health=WarmupHealth;
        else
            Other.Health=199;
    }

    if(bEnhancedNetCodeEnabledAtStartOfMap)
    {
        SpawnCollisionCopy(Other);
        RemoveOldPawns();
    }

    if (UTComp_xPawn(Other) != none) {
        UTComp_xPawn(Other).MultiDodgesRemaining = RepInfo.MaxMultiDodges;
    }

    Super.ModifyPlayer(Other);
}


function DriverEnteredVehicle(Vehicle V, Pawn P)
{
	SpawnCollisionCopy(V);

    if( NextMutator != none )
		NextMutator.DriverEnteredVehicle(V, P);
}

function SpawnCollisionCopy(Pawn Other)
{

    if(PCC==None)
    {
        PCC = Spawn(class'PawnCollisionCopy');
        PCC.SetPawn(Other);
    }
    else
        PCC.AddPawnToList(Other);

}

function RemoveOldPawns()
{
    PCC = PCC.RemoveOldPawns();
}

function ListPawns()
{
    local PawnCollisionCopy PCC2;
    for(PCC2=PCC; PCC2!=None; PCC2=PCC2.Next)
       PCC2.Identify();
}

static function bool IsPredicted(actor A)
{
   if(A == none || A.IsA('xPawn'))
       return true;
   //Fix up vehicle a bit, we still wanna predict if its in the list w/o a driver
   if((A.IsA('Vehicle') && Vehicle(A).Driver!=None))
       return true;
   return false;
}

// Whether a NewNet shot may start from the eye position V its client sent. The
// client's eye is smoothed (steps, crouching, view bob) and the server's isn't, so
// the height is judged against the range a smoothed eye can be in: up to 35 units
// sideways and 50 up or down from Location + BaseEyeHeight. ClientLag is the shot's
// uncapped rewind time (PingDT), about the shooter's round trip.
// From WSUTComp (Calypto), GPLv3.
final function bool IsReasonableFireStart(Pawn P, vector V, float ClientLag)
{
    local vector D;
    local UTComp_xPawn X;
    local float Extra;

    if(P == None)
        return true;

    D = V - P.Location;
    D.Z -= P.BaseEyeHeight;
    if(D.X*D.X + D.Y*D.Y < 1250.0 && Abs(D.Z) < 50.0)
        return true;

    // Push Grace: a hit that reached the server first pushed the shooter (and put a
    // walking pawn in falling physics). The client only learns of it from the position
    // correction, about one round trip later, so a shot fired meanwhile starts where
    // the client was without the push. Allow for the drift since the push began, if
    // the client can't have been corrected yet and the start is in sight of the
    // server's eye.
    if(!bPushedFireStartGrace)
        return false;
    X = UTComp_xPawn(P);
    if(X == None || Level.TimeSeconds - X.NewNetPushLast > ClientLag + AverDT + PUSH_GRACE_SLACK)
        return false;
    Extra = FMin((Level.TimeSeconds - X.NewNetPushStart)
        * (X.NewNetPushSpeed + X.DodgeSpeedFactor * X.GroundSpeed), PUSH_GRACE_MAX);
    if(Abs(D.Z) >= 50.0 + Extra)
        return false;
    Extra += 35.36;
    if(D.X*D.X + D.Y*D.Y >= Extra*Extra)
        return false;
    return FastTrace(V, P.Location + P.BaseEyeHeight * vect(0,0,1));
}

// How far back the enhanced netcode can rewind, in game time: the history each
// collision copy keeps. PawnCollisionHistoryLength is the most ping to make up for,
// in real seconds. The netcode's clock runs in game time, which runs
// Level.TimeDilation (1.1 x game speed) times as fast as real time, so the same ping
// needs more game time on a faster server. At least 0.3 s of game time, since
// projectiles are moved ahead up to 0.275 s.
final function float RewindLimit()
{
    return FMax(FClamp(PawnCollisionHistoryLength, 0.3, 1.0) * Level.TimeDilation, 0.3);
}


function SetupTeamOverlay()
{
    if(!bEnableTeamOverlay || !Level.Game.bTeamGame)
        return;
    if (OverlayClass==None)
    {
        OverlayClass=Spawn(class'UTComp_OverlayUpdate', self);
        OverlayClass.UTCompMutator=self;
        OverlayClass.InitializeOverlay();
    }
}

function SetupWarmup()
{
    if(!bEnableWarmup || Level.Game.IsA('ASGameInfo') || Level.Game.IsA('Invasion') || Level.Title~="Bollwerk Ruins 2004 - Pro Edition")
    {
        bWarmupDisabled = true;
        return;
    }

    if(WarmupClass==None)
        WarmupClass=Spawn(Class'UTComp_Warmup', self);

    WarmupClass.iWarmupTime=WarmupTime;

    WarmupClass.fReadyPercent=WarmupReadyPercentRequired;
    WarmupClass.InitializeWarmup();
}

function SetupVoting()
{
    if(!bEnableVoting)
        return;
    if(VotingClass==None)
    {
        VotingClass=Spawn(class'UTComp_VotingHandler', self);
        VotingClass.fVotingTime=VotingTimeLimit;
        VotingClass.fVotingPercent=VotingPercentRequired;
        VotingClass.InitializeVoting();
        VotingClass.UTCompMutator=Self;
    }
}

function SetupStats()
{
    Class'xWeapons.TransRecall'.Default.Transmaterials[0]=None;
    Class'xWeapons.TransRecall'.Default.Transmaterials[1]=None;

    if(!bEnableWeaponStats)
        return;
    if(bEnableEnhancedNetcode)
        class'xWeapons.ShieldFire'.default.AutoFireTestFreq=0.05;

    class'xWeapons.AssaultRifle'.default.FireModeClass[0] = Class'UTCompvBoM.UTComp_AssaultFire';
    class'xWeapons.AssaultRifle'.default.FireModeClass[1] = Class'UTCompvBoM.UTComp_AssaultGrenade';

    class'xWeapons.BioRifle'.default.FireModeClass[0] = Class'UTCompvBoM.UTComp_BioFire';
    class'xWeapons.BioRifle'.default.FireModeClass[1] = Class'UTCompvBoM.UTComp_BioChargedFire';

    class'xWeapons.ShockRifle'.default.FireModeClass[0] = Class'UTCompvBoM.UTComp_ShockBeamFire';
    class'xWeapons.ShockRifle'.default.FireModeClass[1] = Class'UTCompvBoM.UTComp_ShockProjFire';

    class'xWeapons.LinkGun'.default.FireModeClass[0] = Class'UTCompvBoM.UTComp_LinkAltFire';
    class'xWeapons.LinkGun'.default.FireModeClass[1] = Class'UTCompvBoM.UTComp_LinkFire';

    class'xWeapons.MiniGun'.default.FireModeClass[0] = Class'UTCompvBoM.UTComp_MinigunFire';
    class'xWeapons.MiniGun'.default.FireModeClass[1] = Class'UTCompvBoM.UTComp_MinigunAltFire';

    class'xWeapons.FlakCannon'.default.FireModeClass[0] = Class'UTCompvBoM.UTComp_FlakFire';
    class'xWeapons.FlakCannon'.default.FireModeClass[1] = Class'UTCompvBoM.UTComp_FlakAltFire';

    class'xWeapons.RocketLauncher'.default.FireModeClass[0] = Class'UTCompvBoM.UTComp_RocketFire';
    class'xWeapons.RocketLauncher'.default.FireModeClass[1] = Class'UTCompvBoM.UTComp_RocketMultiFire';

    class'xWeapons.SniperRifle'.default.FireModeClass[0]= Class'UTCompvBoM.UTComp_SniperFire';
    class'UTClassic.ClassicSniperRifle'.default.FireModeClass[0]= Class'UTCompvBoM.UTComp_ClassicSniperFire';

    class'Onslaught.ONSMineLayer'.default.FireModeClass[0] = Class'UTCompvBoM.UTComp_ONSMineThrowFire';

    class'Onslaught.ONSGrenadeLauncher'.default.FireModeClass[0] =Class'UTCompvBoM.UTComp_ONSGrenadeFire';

    class'OnsLaught.ONSAvril'.default.FireModeClass[0] =Class'UTCompvBoM.UTComp_ONSAvrilFire';

    class'xWeapons.SuperShockRifle'.default.FireModeClass[0]=class'UTCompvBoM.UTComp_SuperShockBeamFire';
    class'xWeapons.SuperShockRifle'.default.FireModeClass[1]=class'UTCompvBoM.UTComp_SuperShockBeamFire';

 }


simulated function Tick(float DeltaTime)
{
    local PlayerController PC;
    local Mutator M;
    local int x;

    if(Level.NetMode==NM_DedicatedServer)
    {
        if(bEnhancedNetCodeEnabledAtStartOfMap)
        {
            if (bDefaultWeaponsChanged == false) {
                bDefaultWeaponsChanged = true;
                // replace DefaultWeaponName (fix for simple Arena mutators)
                for(M = Level.Game.BaseMutator; M != None; M = M.NextMutator)
                    if (M.DefaultWeaponName != "")
                        for (x = 0; x < ArrayCount(ReplacedWeaponClasses); x++)
                            if (M.DefaultWeaponName ~= WeaponClassNames[x])
                                M.DefaultWeaponName = string(WeaponClasses[x]);
            }

            ClientTimeStamp+=DeltaTime;
            counter+=1;
            StampArray[counter & 255] = ClientTimeStamp;
            AverDT = (9.0*AverDT + DeltaTime) * 0.1;
            SetPawnStamp();
            if(ClientTimeStamp > LastReplicatedAverDT + AVERDT_SEND_PERIOD)
            {
                StampInfo.ReplicatedAverDT(AverDT);
                LastReplicatedAverDT = ClientTimeStamp;
            }
        }

        if (!bEnableAutoDemoRec || bDemoStarted || (default.bEnableWarmup && !bWarmupDisabled) || Level.Game.bWaitingToStartMatch)
            return;
        else
           AutoDemoRecord();
        return;
    }

    if( FPM==None && Level.NetMode == NM_Client)
        FPM = Spawn(Class'FakeProjectileManager');

    if(bHasInteraction)
        return;
    PC=Level.GetLocalPlayerController();

    if(PC!=None)
    {
        class'UTComp_ClientSettings'.static.Get(); // sets the overlay's default values
        PC.Player.InteractionMaster.AddInteraction("UTCompvBoM.UTComp_Overlay", PC.Player);
        bHasInteraction=True;
        class'DamTypeLinkShaft'.default.bSkeletize=false;
    }
}

// Sends the tick count to clients in the rotation of the timestamp pawn, and
// creates the timestamp controller and pawn whenever they are missing
function SetPawnStamp()
{
    local rotator R;
    local int i;
    local Pawn P;

    if(countercontroller == None || countercontroller.bDeleteMe)
        countercontroller = spawn(class'TimeStamp_Controller');
    if(countercontroller == None)
        return;

    if(countercontroller.Pawn == None || countercontroller.Pawn.bDeleteMe)
    {
        P = spawn(countercontroller.PawnClass);
        if(P == None)
            return;
        countercontroller.Possess(P);
    }

    R.Yaw = (counter & 255)*256;
    i = (counter >> 8) & 255;
    R.Pitch = i*256;

    countercontroller.Pawn.SetRotation(R);
}

simulated function float GetStamp(int stamp)
{
   return StampArray[stamp%256];
}

function ReplacePawnAndPC()
{
    if(Level.Game.DefaultPlayerClassName~="xGame.xPawn")
        Level.Game.DefaultPlayerClassName="UTCompvBoM.UTComp_xPawn";
    if(class'xPawn'.default.ControllerClass==class'XGame.XBot') //bots don't skin otherwise
        class'xPawn'.default.ControllerClass=class'UTCompvBoM.UTComp_xBot';

    Level.Game.PlayerControllerClassName="UTCompvBoM.BS_xPlayer";
}

function SpawnReplicationClass()
{
    local int i;
    if(RepInfo==None)
        RepInfo=Spawn(class'UTComp_ServerReplicationInfo', self);

    RepInfo.bEnableVoting=bEnableVoting;
    RepInfo.EnableBrightSkinsMode=Clamp(EnableBrightSkinsMode,1,3);
    RepInfo.bEnableClanSkins=bEnableClanSkins;
    RepInfo.bEnableTeamOverlay=bEnableTeamOverlay;
    RepInfo.EnableHitSoundsMode=EnableHitSoundsMode;
    RepInfo.bEnableScoreboard=bEnableScoreboard;
    RepInfo.bEnableWarmup=bEnableWarmup;
    RepInfo.bEnableWeaponStats=bEnableWeaponStats;
    RepInfo.bEnablePowerupStats=bEnablePowerupStats;
    RepInfo.bEnableBrightskinsVoting=bEnableBrightskinsVoting;
    RepInfo.bEnableHitsoundsVoting=bEnableHitsoundsVoting;
    RepInfo.bEnableWarmupVoting=bEnableWarmupVoting;
    RepInfo.bEnableTeamOverlayVoting=bEnableTeamOverlayVoting;
    RepInfo.bEnableMapVoting=bEnableMapVoting;
    RepInfo.bEnableGametypeVoting=bEnableGametypeVoting;
    RepInfo.ServerMaxPlayers=ServerMaxPlayers;
    RepInfo.bEnableDoubleDamage=bEnableDoubleDamage;
    RepInfo.bEnableDoubleDamageVoting=bEnableDoubleDamageVoting;
    RepInfo.MaxPlayersClone=Level.Game.MaxPlayers;
    RepInfo.bEnableAdvancedVotingOptions=bEnableAdvancedVotingOptions;
    RepInfo.bEnableTimedOvertimeVoting=bEnableTimedOvertimeVoting;
    RepInfo.bEnableTimedOvertime=bEnableTimedOvertime;
    RepInfo.bEnableEnhancedNetcode=bEnableEnhancedNetcode;
    RepInfo.bEnableEnhancedNetcodeVoting=bEnableEnhancedNetcodeVoting;
    RepInfo.InstaFireRate = FClamp(InstaFireRate, 0.2, 2.0);
    RepInfo.bSSRPassThrough = bSSRPassThrough;
    RepInfo.SlopeClearance = FClamp(SlopeClearance, 0.0, 1.0);
    RepInfo.NetMoveDelta = FClamp(NetMoveDelta, 0.0, 0.05);
    RepInfo.MaxMultiDodges = MaxMultiDodges;
    RepInfo.MinNetSpeed = MinNetSpeed;
    RepInfo.MaxNetSpeed = MaxNetSpeed;
    RepInfo.bShieldFix=bShieldFix;
    repinfo.bAllowRestartVoteEvenIfMapVotingIsTurnedOff = bAllowRestartVoteEvenIfMapVotingIsTurnedOff;
    for(i=0; i<VotingGametype.Length && i<ArrayCount(RepInfo.VotingNames); i++)
        RepInfo.VotingNames[i]=VotingGametype[i].GameTypeName;

    for(i=0; i<VotingGametype.Length && i<ArrayCount(RepInfo.VotingOptions); i++)
        RepInfo.VotingOptions[i]=VotingGametype[i].GameTypeOptions;

    if(Level.Game.IsA('CTFGame') || Level.Game.IsA('ONSONslaughtGame') || Level.Game.IsA('ASGameInfo') || Level.Game.IsA('xBombingRun')
    || Level.Game.IsA('xMutantGame') || Level.Game.IsA('xLastManStandingGame') || Level.Game.IsA('xDoubleDom') || Level.Game.IsA('Invasion'))
       bEnableTimedOvertime=False;
}

function PostBeginPlay()
{
	local UTComp_GameRules G;
	local mutator M;
	local string URL;
    local string mutatorClass;

	Super.PostBeginPlay();

	URL = Level.GetLocalURL();
	URL = Mid(URL, InStr(URL, "?"));
	ParseURL(URl);
    SetupTeamOverlay();
    SetupWarmup();
    SpawnReplicationClass();

    G = spawn(class'UTComp_GameRules');
    G.UTCompMutator=self;
	G.OVERTIMETIME=TimedOverTimeLength;

    if ( Level.Game.GameRulesModifiers == None )
		Level.Game.GameRulesModifiers = G;
	else
		Level.Game.GameRulesModifiers.AddGameRules(G);

    if(StampInfo == none && bEnhancedNetCodeEnabledAtStartOfMap)
       StampInfo = Spawn(class'TimeStamp');

    // The netcode debug log only has the enhanced netcode's shots to write
    if (NetcodeDebugLog > 0 && bEnhancedNetCodeEnabledAtStartOfMap && Level.NetMode != NM_Standalone)
    {
        NetcodeLog = Spawn(class'UTComp_NetcodeLog');
        if (NetcodeLog != None)
        {
            NetcodeLog.OpenServer(self, NetcodeDebugLog);
            Log("Netcode debug log: UserLogs\\" $ NetcodeLog.FileName $ ".log", 'UTComp');
        }
    }

    for(M=Level.Game.BaseMutator; M!=None; M=M.NextMutator)
    {
        mutatorClass = string(M.Class);

        if(mutatorClass~="SpawnGrenades.MutSN")
            return;
    }

    class'GrenadeAmmo'.default.InitialAmount = NumGrenadesOnSpawn;
}

simulated function bool InStrNonCaseSensitive(String S, string S2)
{
    local int i;
    for(i=0; i<=(Len(S)-Len(S2)); i++)
    {
        if(Mid(S, i, Len(s2))~=S2)
            return true;
    }
    return false;
}

function bool CheckReplacement(Actor Other, out byte bSuperRelevant)
{
    local LinkedReplicationInfo lPRI;
    local int x, i;
	local WeaponLocker L;

    bSuperRelevant = 0;

    if(bEnhancedNetCodeEnabledAtStartOfMap)
    {
        if (xWeaponBase(Other) != None)
    	{
	    	for (x = 0; x < ArrayCount(ReplacedWeaponClasses); x++)
	    		if (xWeaponBase(Other).WeaponType == ReplacedWeaponClasses[x])
	    		{
                	xWeaponBase(Other).WeaponType = WeaponClasses[x];
                 }
	    	         	return true;

        }
	    else if (WeaponPickup(Other) != None)
    	{
             for (x = 0; x < ArrayCount(ReplacedWeaponPickupClasses); x++)
		    	if ( Other.Class == ReplacedWeaponPickupClasses[x])
		    	{
                    ReplaceWith(Other, WeaponPickupClassNames[x]);
                    return false;
	     		}
	        //sigh, need this in case we can't change the wep-base
    	}
    	else if (WeaponLocker(Other) != None)
    	{
            L = WeaponLocker(Other);
    		for (x = 0; x < ArrayCount(ReplacedWeaponClasses); x++)
    			for (i = 0; i < L.Weapons.Length; i++)
    				if (L.Weapons[i].WeaponClass == ReplacedWeaponClasses[x])
    					L.Weapons[i].WeaponClass = WeaponClasses[x];
    		return true;
    	}
	}
    if (PlayerReplicationInfo(Other)!=None)
    {
        if(PlayerReplicationInfo(Other).CustomReplicationInfo!=None)
        {
            lPRI=PlayerReplicationInfo(Other).CustomReplicationInfo;
            while(lPRI.NextReplicationInfo!=None)
            {
                 lPRI=lPRI.NextReplicationInfo;
            }
            lPRI.NextReplicationInfo=Spawn(class'UTComp_PRI', Other.Owner);
            if(bEnhancedNetCodeEnabledAtStartOfMap)
                lPRI.NextReplicationInfo.NextReplicationInfo = Spawn(class'NewNet_PRI', Other.Owner);
        }
        else
        {
            PlayerReplicationInfo(Other).CustomReplicationInfo=Spawn(class'UTComp_PRI', Other.Owner);
            if(bEnhancedNetCodeEnabledAtStartOfMap)
                PlayerReplicationInfo(Other).CustomReplicationInfo.NextReplicationInfo = Spawn(class'NewNet_PRI', Other.Owner);
        }
    }

    if (Other.IsA('UDamagePack') && !GetDoubleDamage())
    {
       return false;
    }
    return true;
}

function bool SniperCheckReplacement( Actor Other, out byte bSuperRelevant )
{
	local int i;
	local WeaponLocker L;

	bSuperRelevant = 0;
    if ( xWeaponBase(Other) != None )
    {
		if ( xWeaponBase(Other).WeaponType == class'UTClassic.ClassicSniperRifle' )
			xWeaponBase(Other).WeaponType = class'XWeapons.SniperRifle';
	}
	else if ( ClassicSniperRiflePickup(Other) != None )
		ReplaceWith( Other, "XWeapons.SniperRiflePickup");
	else if ( ClassicSniperAmmoPickup(Other) != None )
		ReplaceWith( Other, "XWeapons.SniperAmmoPickup");
	else if ( WeaponLocker(Other) != None )
	{
		L = WeaponLocker(Other);
		for (i = 0; i < L.Weapons.Length; i++)
			if (L.Weapons[i].WeaponClass == class'ClassicSniperRifle')
				L.Weapons[i].WeaponClass = class'SniperRifle';
		return true;
	}
	else
		return true;
	return false;
}

function bool getDoubleDamage()
{
   SetupDD();
   return bEnableDoubleDamage;
}


function ModifyLogin(out string Portal, out string Options)
{
    local bool bSeeAll;
	local bool bSpectator;


    if (Level.game == none) {
		Log ("utv2004s: Level.game is none?");
		return;
	}

	if (origcontroller != "") {
		Level.Game.PlayerControllerClassName = origcontroller;
		Level.Game.PlayerControllerClass = origcclass;
		origcontroller = "";
	}

    bSpectator = ( Level.Game.ParseOption( Options, "SpectatorOnly" ) ~= "1" );
    bSeeAll = ( Level.Game.ParseOption( Options, "UTVSeeAll" ) ~= "true" );

	if (bSeeAll && bSpectator) {
		Log ("utv2004s: Creating utv controller");
		origcontroller = Level.Game.PlayerControllerClassName;
		origcclass = Level.Game.PlayerControllerClass;
		Level.Game.PlayerControllerClassName = "UTCompvBoM.UTV_BS_xPlayer";
		Level.Game.PlayerControllerClass = none;
	}

    if(Level.Game.ScoreBoardType~="xInterface.ScoreBoardDeathMatch")
    {
        if(bEnableScoreBoard)
            Level.Game.ScoreBoardType="UTCompvBoM.UTComp_ScoreBoard";
        else
            Level.Game.ScoreBoardType="UTCompvBoM.UTComp_ScoreBoardDM";
    }
    else if(Level.Game.ScoreBoardType~="xInterface.ScoreBoardTeamDeathMatch")
    {
        if(bEnableScoreBoard)
            Level.Game.ScoreBoardType="UTCompvBoM.UTComp_ScoreBoard";
        else
            Level.Game.ScoreBoardType="UTCompvBoM.UTComp_ScoreBoardTDM";
    }
    else if(Level.Game.ScoreBoardType~="UT2k4Assault.ScoreBoard_Assault")
    {
        Level.Game.ScoreBoardType="UTCompvBoM.UTComp_ScoreBoard_AS";
    }
    else if(Level.game.scoreboardtype~="BonusPack.MutantScoreboard")
    {
        Level.Game.ScoreBoardType="UTCompvBoM.UTComp_ScoreBoard_Mutant";
    }

    Super.ModifyLogin(Portal, Options);

    if(level.game.hudtype~="xInterface.HudCTeamDeathmatch")
        Level.Game.HudType="UTCompvBoM.UTComp_HudCTeamDeathmatch";
    else if(level.game.hudtype~="xInterface.HudCDeathmatch")
        Level.Game.HudType="UTCompvBoM.UTComp_HudCDeathmatch";
    else if(level.game.hudtype~="xInterface.HudCBombingRun")
        Level.Game.HudType="UTCompvBoM.UTComp_HudCBombingRun";
    else if(level.game.hudtype~="xInterface.HudCCaptureTheFlag")
        Level.Game.HudType="UTCompvBoM.UTComp_HudCCaptureTheFlag";
    else if(level.game.hudtype~="xInterface.HudCDoubleDomination")
        Level.Game.HudType="UTCompvBoM.UTComp_HudCDoubleDomination";
    else if(level.game.hudtype~="Onslaught.ONSHUDOnslaught")
        Level.Game.HudType="UTCompvBoM.UTComp_ONSHUDOnslaught";
    else if(level.game.hudtype~="SkaarjPack.HudInvasion")
        Level.Game.HudType="UTCompvBoM.UTComp_HudInvasion";
    else if(level.game.hudtype~="BonusPack.HudLMS")
        Level.Game.HudType="UTCompvBoM.UTComp_HudLMS";
    else if(level.game.hudtype~="BonusPack.HudMutant")
        Level.Game.HudType="UTCompvBoM.UTComp_HudMutant";
    else if(level.game.hudtype~="ut2k4assault.Hud_Assault")
        Level.Game.HudType="UTCompvBoM.UTComp_Hud_Assault";
}

function GetServerPlayers( out GameInfo.ServerResponseLine ServerState )
{
    local int i;

    if(!Level.Game.bTeamGame)
        return;

    if(bShowTeamScoresInServerBrowser && TeamGame(Level.Game).Teams[0]!=None)
    {
        i = ServerState.PlayerInfo.Length;
        ServerState.PlayerInfo.Length = i+1;
        ServerState.PlayerInfo[i].PlayerName = Chr(0x1B)$chr(10)$chr(245)$chr(10)$"Red Team Score";
        ServerState.PlayerInfo[i].Score = TeamGame(Level.Game).Teams[0].Score;
    }

    if(bShowTeamScoresInServerBrowser && TeamGame(Level.Game).Teams[1]!=None)
    {
        i = ServerState.PlayerInfo.Length;
        ServerState.PlayerInfo.Length = i+1;
        ServerState.PlayerInfo[i].PlayerName =  Chr(0x1B)$chr(10)$chr(245)$chr(10)$"Blue Team Score";
        ServerState.PlayerInfo[i].Score = TeamGame(Level.Game).Teams[1].Score;
    }
}

function ServerTraveling(string URL, bool bItems)
{
   if (NetcodeLog != None)
   {
       NetcodeLog.Finish();
       NetcodeLog = None;
   }

   class'xPawn'.default.ControllerClass=class'XGame.XBot';

   class'GrenadeAmmo'.default.InitialAmount = 4;

   class'xWeapons.AssaultRifle'.default.FireModeClass[0] = Class'xWeapons.AssaultFire';
   class'xWeapons.AssaultRifle'.default.FireModeClass[1] = Class'xWeapons.AssaultGrenade';

    class'xWeapons.BioRifle'.default.FireModeClass[0] = Class'xWeapons.BioFire';
    class'xWeapons.BioRifle'.default.FireModeClass[1] = Class'xWeapons.BioChargedFire';

    class'xWeapons.ShockRifle'.default.FireModeClass[0] = Class'xWeapons.ShockBeamFire';
    class'xWeapons.ShockRifle'.default.FireModeClass[1] = Class'xWeapons.ShockProjFire';

    class'xWeapons.LinkGun'.default.FireModeClass[0] = Class'xWeapons.LinkAltFire';
    class'xWeapons.LinkGun'.default.FireModeClass[1] = Class'xWeapons.LinkFire';

    class'xWeapons.MiniGun'.default.FireModeClass[0] = Class'xWeapons.MinigunFire';
    class'xWeapons.MiniGun'.default.FireModeClass[1] = Class'xWeapons.MinigunAltFire';

    class'xWeapons.FlakCannon'.default.FireModeClass[0] = Class'xWeapons.FlakFire';
    class'xWeapons.FlakCannon'.default.FireModeClass[1] = Class'xWeapons.FlakAltFire';

    class'xWeapons.RocketLauncher'.default.FireModeClass[0] = Class'xWeapons.RocketFire';
    class'xWeapons.RocketLauncher'.default.FireModeClass[1] = Class'xWeapons.RocketMultiFire';

    class'xWeapons.SniperRifle'.default.FireModeClass[0]= Class'xWeapons.SniperFire';
    class'UTClassic.ClassicSniperRifle'.default.FireModeClass[0]= Class'UTClassic.ClassicSniperFire';

    class'Onslaught.ONSMineLayer'.default.FireModeClass[0] = Class'Onslaught.ONSMineThrowFire';

    class'Onslaught.ONSGrenadeLauncher'.default.FireModeClass[0] =Class'UTCompvBoM.UTComp_ONSGrenadeFire';

    class'OnsLaught.ONSAvril'.default.FireModeClass[0] =Class'Onslaught.ONSAvrilFire';

    class'xWeapons.SuperShockRifle'.default.FireModeClass[0]=class'xWeapons.SuperShockBeamFire';
    class'xWeapons.SuperShockRifle'.default.FireModeClass[1]=class'xWeapons.SuperShockBeamFire';

   ParseUrl(Url);

   Super.ServerTraveling(url, bitems);
}

function ParseURL(string Url)
{
   local string Skinz0r, Sounds, overlay, warmup, dd, TimedOver
   , TimedOverLength, grenadesonspawn, enableenhancednetcode;
   local array<string> Parts;
   local int i;


    Split(Url, "?", Parts);

   for(i=0; i<Parts.Length; i++)
   {
       if(Parts[i]!="")
       {
           if(Left(Parts[i],Len("BrightSkinsMode"))~= "BrightSkinsMode")
               Skinz0r=Right(Parts[i], Len(Parts[i])-Len("BrightSkinsMode")-1);
           if(Left(Parts[i],Len("HitSoundsMode"))~= "HitSoundsMode")
               Sounds=Right(Parts[i], Len(Parts[i])-Len("HitSoundsMode")-1);
           if(Left(Parts[i],Len("EnableTeamOverlay"))~= "EnableTeamOverlay")
               Overlay=Right(Parts[i], Len(Parts[i])-Len("EnableTeamOverlay")-1);
           if(Left(Parts[i],Len("EnableWarmup"))~= "EnableWarmup")
               Warmup=Right(Parts[i], Len(Parts[i])-Len("EnableWarmup")-1);
           if(Left(Parts[i],Len("DoubleDamage"))~= "DoubleDamage")
               DD=Right(Parts[i], Len(Parts[i])-Len("DoubleDamage")-1);
           if(Left(Parts[i],Len("EnableTimedOverTime"))~= "EnableTimedOverTime")
               TimedOver=Right(Parts[i], Len(Parts[i])-Len("EnableTimedOverTime")-1);
           if(Left(Parts[i],Len("TimedOverTimeLength"))~= "TimedOverTimeLength")
               TimedOverLength=Right(Parts[i], Len(Parts[i])-Len("TimedOverTimeLength")-1);
           if(Left(Parts[i],Len("GrenadesOnSpawn"))~= "GrenadesOnSpawn")
               GrenadesOnSpawn=Right(Parts[i], Len(Parts[i])-Len("GrenadesOnSpawn")-1);
           if(Left(Parts[i],Len("EnableEnhancedNetcode"))~= "EnableEnhancedNetcode")
               EnableEnhancedNetcode=Right(Parts[i], Len(Parts[i])-Len("EnableEnhancedNetcode")-1);
       }
   }
   if(Skinz0r !="" && int(Skinz0r)<4 && int(Skinz0r)>0)
   {
       default.EnableBrightskinsMode=Int(Skinz0r);
       EnableBrightskinsMode = default.EnableBrightskinsMode;
   }
   if(Sounds !="" && int(Sounds)<3 && int(Sounds)>=0)
   {
       default.EnableHitsoundsMode=Int(Sounds);
       EnableHitsoundsMode = default.EnableHitsoundsMode;
   }
   if(Overlay !="" && (Overlay~="False" || Overlay~="True"))
   {
       default.bEnableTeamOverlay=Overlay~="True";
       bEnableTeamOverlay = default.bEnableTeamOverlay;
   }
   if(Warmup !="" && (Warmup~="False" || Warmup~="True"))
   {
       default.bEnableWarmup=(Warmup~="True");
       bEnableWarmup=default.bEnableWarmup;
   }
   if(DD !="" && (DD~="False" || DD~="True"))
   {
       default.bEnableDoubleDamage=(DD~="True");
       bEnableDoubleDamage = default.bEnableDoubleDamage;
   }
   if(TimedOverLength !="" && int(TimedOverLength)>=0)
   {
       if(int(TimedOverLength) == 0)
          default.bEnableTimedOverTime=false;
       else
       {
          default.TimedOvertimeLength=60*Int(TimedOverLength);
          default.bEnableTimedOverTime=True;
       }
       bEnableTimedOverTime = default.bEnableTimedOverTime;
       TimedOvertimeLength = default.TimedOvertimeLength;
   }
   if(GrenadesOnSpawn !="" && int(GrenadesOnSpawn)<9 && int(GrenadesOnSpawn)>=0)
   {
       default.NumGrenadesOnSpawn=Int(GrenadesOnSpawn);
       NumGrenadesOnSpawn = default.NumGrenadesOnSpawn;
   }
   if(EnableEnhancedNetcode !="" && (EnableEnhancedNetcode~="false" || EnableEnhancedNetcode~="True"))
   {
       default.bEnableEnhancedNetcode=(EnableEnhancedNetcode~="True");
       bEnhancedNetCodeEnabledAtStartOfMap=default.bEnableEnhancedNetcode;
       bEnableEnhancedNetcode = default.bEnableEnhancedNetCode;
   }
   StaticSaveConfig();
   // Keeps the copy up to date at the start of every map (PostBeginPlay calls
   // this), including changes made in WebAdmin during the last map.
   class'UTComp_ServerSettings'.static.Get().SaveFrom(self);
}

function AutoDemoRecord()
{
    if(class'UTCompvBoM.MutUTComp'.default.bEnableAutoDemorec)
    {
        ConsoleCommand("Demorec"@CreateAutoDemoRecName());
    }
    bDemoStarted=true;
}

function string CreateAutoDemoRecName()
{
    local string S;
    S=class'UTCompvBoM.MutUTComp'.default.AutoDemoRecMask;
    S=Repl(S, "%p", CreatePlayerString());
    S=Repl(S, "%t", CreateTimeString());
    S=StripIllegalWindowsCharacters(S);
    return S;
}

function string CreatePlayerString()
{
    local controller C;
    local array<string> RedPlayerNames;
    local array<string> BluePlayerNames;
    local string ReturnString;
    local int i;

    for(C=Level.ControllerList; C!=None; C=C.NextController)
    {
        if(PlayerController(C)!=None && C.PlayerReplicationInfo!=None && !C.PlayerReplicationInfo.bOnlySpectator && C.PlayerReplicationInfo.PlayerName!="")
        {
            if(C.GetTeamNum()==1)
                BluePlayerNames[BluePlayerNames.Length]=C.PlayerReplicationInfo.PlayerName;
            else
                RedPlayerNames[RedPlayerNames.Length]=C.PlayerReplicationInfo.PlayerName;
        }
    }

    if(BluePlayerNames.Length>0 && RedPlayerNames.Length>0)
    {
         ReturnString=BluePlayerNames[0];
         for(i=1; i<BluePlayerNames.Length && i<4; i++)
         {
             ReturnString$="-"$BluePlayerNames[i];
         }
         ReturnString$="-vs-"$RedPlayerNames[0];
         for(i=1; i<RedPlayerNames.Length && i<4; i++)
         {
             ReturnString$="-"$RedPlayerNames[i];
         }
    }
    else if(RedPlayerNames.Length>0)
    {
        ReturnString=RedPlayerNames[0];
        for(i=1; i<RedPlayerNames.Length && i<8; i++)
        {
            ReturnString$="-vs-"$RedPlayerNames[i];
        }
    }
    else if(BluePlayerNames.Length>0)
    {
         ReturnString=BluePlayerNames[0];
         for(i=1; i<BluePlayerNames.Length && i<4; i++)
         {
             ReturnString$="-"$BluePlayerNames[i];
         }
         returnString$="-vs-EmptyTeam";
    }
    returnstring=Left(returnstring, 100);
    return ReturnString;
}

function GetServerDetails( out GameInfo.ServerResponseLine ServerState )
{
    local int i;
    super.GetServerDetails(ServerState);

	i = ServerState.ServerInfo.Length;
	ServerState.ServerInfo.Length = i+2;
	ServerState.ServerInfo[i].Key = FriendlyVersionPrefix;
	ServerState.ServerInfo[i].Value = FriendlyVersionNumber;
	ServerState.ServerInfo[i+1].Key = "Enhanced Netcode";
	ServerState.ServerInfo[i+1].Value = string(bEnhancedNetCodeEnabledAtStartOfMap);
}

function string CreateTimeString()
{
    local string hourdigits, minutedigits;

    if(Len(level.hour)==1)
        hourDigits="0"$Level.Hour;
    else
        hourDigits=Left(level.Hour, 2);
    if(len(level.minute)==1)
        minutedigits="0"$Level.Minute;
    else
        minutedigits=Left(Level.Minute, 2);

   return hourdigits$"-"$minutedigits;
}

simulated function string StripIllegalWindowsCharacters(string S)
{
   S=repl(S, ".", "-");
   S=repl(S, "*", "-");
   S=repl(S, ":", "-");
   S=repl(S, "|", "-");
   S=repl(S, "/", "-");
   S=repl(S, ";", "-");
   S=repl(S, "\\","-");
   S=repl(S, ">", "-");
   S=repl(S, "<", "-");
   S=repl(S, "+", "-");
   S=repl(S, " ", "-");
   S=repl(S, "?", "-");
   return S;
}

// The WebAdmin group (Defaults menu) shows the version: "UTComp (SHOv2)" for the
// package UTCompSHOv2. It is only a label there, so it can change with each version.
static function FillPlayInfo (PlayInfo PlayInfo)
{
    local string Group, Package;

    Package = string(default.Class);
    Package = Left(Package, InStr(Package, "."));
    if (Left(Package, 6) ~= "UTComp" && Len(Package) > 6)
        Group = "UTComp (" $ Mid(Package, 6) $ ")";
    else
        Group = "UTComp (" $ Package $ ")";

	PlayInfo.AddClass(Default.Class);
    PlayInfo.AddSetting(Group, "EnableBrightSkinsMode", "Brightskins Mode", 1, 1, "Select", "0;Disabled;1;Epic Style;2;BrighterEpic Style;3;UTComp Style ");
    PlayInfo.AddSetting(Group, "EnableHitSoundsMode", "Hitsounds Mode", 1, 1, "Select", "0;Disabled;1;Line Of Sight;2;Everywhere");
    PlayInfo.AddSetting(Group, "bEnableWarmup", "Enable Warmup", 1, 1, "Check");
    PlayInfo.AddSetting(Group, "bEnableDoubleDamage", "Enable Double Damage", 1, 1, "Check");
    PlayInfo.AddSetting(Group, "bEnableAutoDemoRec", "Enable Serverside Demo-Recording", 1, 1, "Check");
    PlayInfo.AddSetting(Group, "bEnableTeamOverlay", "Enable Team Overlay", 1, 1, "Check");
    PlayInfo.AddSetting(Group, "bEnableEnhancedNetcode", "Enable Enhanced Netcode", 1, 1, "Check");
    PlayInfo.AddSetting(Group, "ServerMaxPlayers", "Voting Max Players",255, 1, "Text","2;0:32",,True,True);
    PlayInfo.AddSetting(Group, "NumGrenadesOnSpawn", "Number of grenades on spawn",255, 1, "Text","2;0:32",,True,True);
    PlayInfo.AddSetting(Group, "MaxMultiDodges", "Number of additional dodges",255, 1, "Text","2;0:99",);
    PlayInfo.AddSetting(Group, "MinNetSpeed", "Minimum NetSpeed for Clients",255, 1, "Text","0;0:100000",);
    PlayInfo.AddSetting(Group, "MaxNetSpeed", "Maximum NetSpeed for Clients",255, 1, "Text","0;0:100000",);
    PlayInfo.AddSetting(Group, "InstaFireRate", "Instagib rifle (SSR) fire rate, seconds between shots",255, 1, "Text","8;0.2:2.0",);
    PlayInfo.AddSetting(Group, "bSSRPassThrough", "Instagib rifle (SSR) beams pass through players", 1, 1, "Check");
    PlayInfo.AddSetting(Group, "PawnCollisionHistoryLength", "Enhanced netcode: most ping it makes up for, in seconds",255, 1, "Text","8;0.3:1.0",);
    PlayInfo.AddSetting(Group, "bPushedFireStartGrace", "Enhanced netcode: Push Grace (shots fired as a hit pushes you)", 1, 1, "Check");
    PlayInfo.AddSetting(Group, "SlopeClearance", "Steep slope clearance, in units (0 = off)",255, 1, "Text","8;0.0:1.0",);
    PlayInfo.AddSetting(Group, "NetMoveDelta", "Seconds between player move updates (0 = off, 0.011 = 3374 rate)",255, 1, "Text","8;0.0:0.05",);
    PlayInfo.AddSetting(Group, "NetcodeDebugLog", "Netcode debug log (files in UserLogs)",255, 1, "Select", "0;Off;1;Problems only;2;Every shot");

    PlayInfo.AddSetting(Group, "bEnableVoting", "Enable Voting", 1, 1, "Check");
    PlayInfo.AddSetting(Group, "bEnableBrightskinsVoting", "Allow players to vote on Brightskins settings", 1, 1,"Check");
    PlayInfo.AddSetting(Group, "bEnableWarmupVoting", "Allow players to vote on Warmup setting", 1, 1,"Check");
    PlayInfo.AddSetting(Group, "bEnableHitsoundsVoting", "Allow players to vote on Hitsounds settings", 1, 1,"Check");
    PlayInfo.AddSetting(Group, "bEnableTeamOverlayVoting", "Allow players to vote on team overlay setting", 1, 1,"Check");
    PlayInfo.AddSetting(Group, "bEnableEnhancedNetcodeVoting", "Allow players to vote on enhanced netcode setting", 1, 1,"Check");
    PlayInfo.AddSetting(Group, "bEnableMapVoting", "Allow players to vote for map changes", 1, 1,"Check");
    PlayInfo.AddSetting(Group, "WarmupTime", "Warmup Time",1, 1, "Text","0;0:1800",,True,True);


    PlayInfo.PopClass();
    super.FillPlayInfo(PlayInfo);
}

static event string GetDescriptionText(string PropName)
{
	switch (PropName)
	{
		case "bEnableWarmup": return "Check this to enable Warmup.";
		case "bEnableDoubleDamage": return "Check this to enable the double damage.";
	    case "EnableBrightSkinsMode": return "Sets the server-forced brightskins mode.";
	    case "EnableHitSoundsMode": return "Sets the server-Forced hitsound mode.";
	    case "bEnableAutoDemoRec": return "Check this to enable a recording of every map, beginning as warmup ends.";
        case "ServerMaxPlayers": return "Set this to the maximum number of players you wish for to allow a client to vote for.";
        case "NumGrenadesOnSpawn": return "Set this to the number of Assault Rifle grenades you wish a player to spawn with.";
        case "MaxMultiDodges": return "Additional dodges players can perform without landing.";
        case "bEnableTeamOverlay": return "Check this to enable the team overlay.";
        case "bEnableEnhancedNetcode": return "Check this to enable the enhanced netcode.";
        case "bEnableVoting": return "Check this to enable voting.";
        case "bEnableBrightSkinsVoting": return "Check this to enable voting for brightskins.";
        case "bEnablehitsoundsVoting": return "Check this to enable voting for hitsounds.";
        case "bEnableTeamOverlayVoting": return "Check this to enable voting for Team Overlay.";
        case "bEnableEnhancedNetcodeVoting": return "Check this to enable voting for Enhanced Netcode.";
        case "bEnableWarmupVoting": return "Check this to enable voting for Warmup.";
        case "bEnableMapVoting": return "Check this to enable voting for Maps.";
        case "WarmupTime": return "Time for warmup. Set this to 0 for unlimited, otherwise it is the time in seconds.";
        case "MinNetSpeed": return "Minimum NetSpeed for clients on this server";
        case "MaxNetSpeed": return "Maximum NetSpeed for clients on this server";
        case "InstaFireRate": return "Seconds between Instagib rifle (SSR) shots, from 0.2 to 2.0. UTComp BoM uses 0.70; the stock game uses 1.1. Needs enhanced netcode: without it, players' own games keep the stock 1.1. Applies from the next map.";
        case "bSSRPassThrough": return "Check this so an Instagib rifle (SSR) beam goes through the players it hits and can hit others behind them. Unchecked, the beam stops at the first player, as in the stock game. Needs enhanced netcode or weapon stats on. Applies from the next map.";
        case "PawnCollisionHistoryLength": return "The most ping, in seconds, the enhanced netcode makes up for when it checks a hit: shooters with more ping are only compensated up to it. Real time, as players' pings are shown: the game speed is taken into account, so 0.35 makes up for 350 ms of ping at any game speed. Allowed: 0.3 to 1.0. Applies from the next map.";
        case "bPushedFireStartGrace": return "A shot fired just as an enemy's hit pushes the shooter still starts where the shooter was on their own screen, instead of from where the push already moved them on the server, so trades where both shots hit count for both players. Off: such shots start from the pushed position and often miss. Applies to the shock rifle, Instagib rifle (SSR), lightning gun, classic sniper rifle, rockets and flak. On by default (as in WSUTComp). Applies from the next map.";
        case "SlopeClearance": return "Keeps players this far (in units) off steep ramps and terrain they slide down, so a high FPS can't sink them into it (stuck on ramps, or falling through terrain). 0.1 is the default (as in WSUTComp); 0 turns it off; up to 1.0. Applies from the next map.";
        case "NetMoveDelta": return "Shortest time, in seconds, between two move updates each player sends to the server. 0.011 (the default) is the 3374-RC3 rule: about 90 a second at any player count (slower if a player's netspeed is too low). 0 keeps the stock 3369 rule: about 90 updates a second with up to 10 players and bots, about 45 above that. More updates mean smoother, more accurate movement on the server, for a little more server CPU and bandwidth. Applies from the next map.";
        case "NetcodeDebugLog": return "Writes the enhanced netcode's Instagib rifle (SSR) shots to a file per map in the server's UserLogs folder (next to System), named UTCompNetcode_PORT_MAP_DATE_TIME.log. Problems only: unregs, ghost hits, refused shots, shots fired with the server's aim, pings above the rewind limit and hits on players behind cover, plus a summary per player at the end of the map (a few KB per map). Every shot: also all other shots, about 200 bytes each (several MB per busy hour). The server never deletes these files. Applies from the next map.";
    }
	return Super.GetDescriptionText(PropName);
}

function bool ReplaceWith(actor Other, string aClassName)
{
	local Actor A;
	local class<Actor> aClass;

	if ( aClassName == "" )
		return true;

	aClass = class<Actor>(DynamicLoadObject(aClassName, class'Class'));
	if ( aClass != None )
		A = Spawn(aClass,Other.Owner,Other.tag,Other.Location, Other.Rotation);
	if ( Other.IsA('Pickup') )
	{
		if ( Pickup(Other).MyMarker != None )
		{
			Pickup(Other).MyMarker.markedItem = Pickup(A);
			if ( Pickup(A) != None )
			{
				Pickup(A).MyMarker = Pickup(Other).MyMarker;
				A.SetLocation(A.Location
					+ (A.CollisionHeight - Other.CollisionHeight) * vect(0,0,1));
			}
			Pickup(Other).MyMarker = None;
		}
		else if ( A.IsA('Pickup') && !A.IsA('WeaponPickup') )
			Pickup(A).Respawntime = 0.0;
	}
	if ( A != None )
	{
		A.event = Other.event;
		A.tag = Other.tag;
		return true;
	}
	return false;
}

function string GetInventoryClassOverride(string InventoryClassName)
{
    local int x;

    if(bEnhancedNetCodeEnabledAtStartOfMap)
        for(x=0; x<ArrayCount(WeaponClassNames); x++)
           if(InventoryClassName ~= WeaponClassNames[x])
               return string(WeaponClasses[x]);

    if ( NextMutator != None )
		return NextMutator.GetInventoryClassOverride(InventoryClassName);

	return InventoryClassName;
}

defaultproperties
{
	bEnableBrightskinsVoting=True
	bEnableHitsoundsVoting=True
	bEnableWarmupVoting=True
	bEnableTeamOverlayVoting=True
	bEnableMapVoting=True
	bEnableGametypeVoting=True
	bEnableTimedOvertimeVoting=True
	VotingPercentRequired=51.000000
	VotingTimeLimit=30.000000
	benableDoubleDamage=True
	EnableBrightSkinsMode=3
	bEnableClanSkins=True
	EnableHitSoundsMode=1
	bEnableScoreboard=True
	bEnableWarmup=True
	WarmupReadyPercentRequired=100.000000
	bEnableWeaponStats=True
	bEnablePowerupStats=True
	bShowTeamScoresInServerBrowser=True
	ServerMaxPlayers=12
	bEnableAdvancedVotingOptions=True
	AlwaysUseThisMutator(0)="UTCompvBoM.MutUTComp"
	AutoDemoRecMask="%d-(%t)-%m-%p"
	EnableWarmupWeaponsMode=1
	WarmupHealth=199
	bForceMapVoteMatchPrefix=True
	TimedOverTimeLength=300
	NumGrenadesOnSpawn=4
	bShieldFix=True
	MinNetSpeed=15000
	MaxNetSpeed=25000
	InstaFireRate=0.700000
	PawnCollisionHistoryLength=0.350000
	bPushedFireStartGrace=True
	bSSRPassThrough=True
	SlopeClearance=0.100000
	NetMoveDelta=0.011000
	VotingGametype(0)=(GametypeOptions="?game=XGame.xDeathMatch?timelimit=15?minplayers=0?goalscore=0?Mutator=XWeapons.MutNoSuperWeapon,XGame.MutNoAdrenaline?weaponstay=false?DoubleDamage=false?GrenadesOnSpawn=4?TimedOverTimeLength=0",GametypeName="1v1")
	VotingGametype(1)=(GametypeOptions="?game=XGame.xDeathMatch?timelimit=15?minplayers=0?goalscore=50?weaponstay=True?DoubleDamage=True?GrenadesOnSpawn=4?TimedOverTimeLength=0",GametypeName="FFA")
	VotingGametype(2)=(GametypeOptions="?game=XGame.xTeamGame?timelimit=20?goalscore=0?minplayers=0?Mutator=XWeapons.MutNoSuperWeapon?FriendlyfireScale=1.00?weaponstay=False?DoubleDamage=True?GrenadesOnSpawn=1?TimedOverTimeLength=5",GametypeName="Team Deathmatch")
	VotingGametype(3)=(GametypeOptions="?game=XGame.xCTFGame?timelimit=20?goalscore=0?minplayers=0?mutator=XGame.MutNoAdrenaline,XWeapons.MutNoSuperWeapon?friendlyfirescale=0?weaponstay=true?DoubleDamage=True?GrenadesOnSpawn=4?TimedOverTimeLength=0",GametypeName="Capture the Flag")
	VotingGametype(4)=(GametypeOptions="?game=Onslaught.ONSOnslaughtGame?timelimit=20?goalscore=1?mutator=XWeapons.MutNoSuperWeapon?minplayers=0?friendlyfirescale=0?weaponstay=True?DoubleDamage=True?GrenadesOnSpawn=4?TimedOverTimeLength=0",GametypeName="Onslaught")
	VotingGametype(6)=(GametypeOptions="?game=UT2k4Assault.ASGameInfo?timelimit=20?goalscore=1?FriendlyFireScale=0,WeaponStay=True?mutator=XWeapons.MutNoSuperWeapon?DoubleDamage=True?GrenadesOnSpawn=4?TimedOverTimeLength=0",GametypeName="Assault")
	VotingGametype(7)=(GametypeOptions="?game=XGame.xDoubleDom?timelimit=20?goalscore=0?FriendlyFireScale=0,WeaponStay=true?mutator=XWeapons.MutNoSuperWeapon?DoubleDamage=true?GrenadesOnSpawn=4?TimedOverTimeLength=0",GametypeName="Double Domination")
	VotingGametype(8)=(GametypeOptions="?game=XGame.xBombingRun?timelimit=20?goalscore=0?FriendlyFireScale=0,WeaponStay=True?mutator=XWeapons.MutNoSuperWeapon?DoubleDamage=True?GrenadesOnSpawn=4?TimedOverTimeLength=0",GametypeName="Bombing Run")
	FriendlyVersionPrefix="UTComp Version"
	FriendlyVersionNumber="BoM"
	bEnableEnhancedNetCodeVoting=True
	WeaponClasses(0)=Class'UTCompvBoM.NewNet_ShockRifle'
	WeaponClasses(1)=Class'UTCompvBoM.NewNet_LinkGun'
	WeaponClasses(2)=Class'UTCompvBoM.NewNet_MiniGun'
	WeaponClasses(3)=Class'UTCompvBoM.NewNet_FlakCannon'
	WeaponClasses(4)=Class'UTCompvBoM.NewNet_RocketLauncher'
	WeaponClasses(5)=Class'UTCompvBoM.NewNet_SniperRifle'
	WeaponClasses(6)=Class'UTCompvBoM.NewNet_BioRifle'
	WeaponClasses(7)=Class'UTCompvBoM.NewNet_AssaultRifle'
	WeaponClasses(8)=Class'UTCompvBoM.NewNet_ClassicSniperRifle'
	WeaponClasses(9)=Class'UTCompvBoM.NewNet_ONSAvril'
	WeaponClasses(10)=Class'UTCompvBoM.NewNet_ONSMineLayer'
	WeaponClasses(11)=Class'UTCompvBoM.NewNet_ONSGrenadeLauncher'
	WeaponClasses(12)=Class'UTCompvBoM.NewNet_SuperShockRifle'
	WeaponClassNames(0)="xWeapons.ShockRifle"
	WeaponClassNames(1)="xWeapons.LinkGun"
	WeaponClassNames(2)="xWeapons.MiniGun"
	WeaponClassNames(3)="xWeapons.FlakCannon"
	WeaponClassNames(4)="xWeapons.RocketLauncher"
	WeaponClassNames(5)="xWeapons.SniperRifle"
	WeaponClassNames(6)="xWeapons.BioRifle"
	WeaponClassNames(7)="xWeapons.AssaultRifle"
	WeaponClassNames(8)="UTClassic.ClassicSniperRifle"
	WeaponClassNames(9)="Onslaught.ONSAVRiL"
	WeaponClassNames(10)="Onslaught.ONSMineLayer"
	WeaponClassNames(11)="Onslaught.ONSGrenadeLauncher"
	WeaponClassNames(12)="xWeapons.SuperShockRifle"
	ReplacedWeaponClasses(0)=Class'XWeapons.ShockRifle'
	ReplacedWeaponClasses(1)=Class'XWeapons.LinkGun'
	ReplacedWeaponClasses(2)=Class'XWeapons.Minigun'
	ReplacedWeaponClasses(3)=Class'XWeapons.FlakCannon'
	ReplacedWeaponClasses(4)=Class'XWeapons.RocketLauncher'
	ReplacedWeaponClasses(5)=Class'XWeapons.SniperRifle'
	ReplacedWeaponClasses(6)=Class'XWeapons.BioRifle'
	ReplacedWeaponClasses(7)=Class'XWeapons.AssaultRifle'
	ReplacedWeaponClasses(8)=Class'UTClassic.ClassicSniperRifle'
	ReplacedWeaponClasses(9)=Class'Onslaught.ONSAVRiL'
	ReplacedWeaponClasses(10)=Class'Onslaught.ONSMineLayer'
	ReplacedWeaponClasses(11)=Class'Onslaught.ONSGrenadeLauncher'
	ReplacedWeaponClasses(12)=Class'XWeapons.SuperShockRifle'
	ReplacedWeaponPickupClasses(0)=Class'XWeapons.ShockRiflePickup'
	ReplacedWeaponPickupClasses(1)=Class'XWeapons.LinkGunPickup'
	ReplacedWeaponPickupClasses(2)=Class'XWeapons.MinigunPickup'
	ReplacedWeaponPickupClasses(3)=Class'XWeapons.FlakCannonPickup'
	ReplacedWeaponPickupClasses(4)=Class'XWeapons.RocketLauncherPickup'
	ReplacedWeaponPickupClasses(5)=Class'XWeapons.SniperRiflePickup'
	ReplacedWeaponPickupClasses(6)=Class'XWeapons.BioRiflePickup'
	ReplacedWeaponPickupClasses(7)=Class'XWeapons.AssaultRiflePickup'
	ReplacedWeaponPickupClasses(8)=Class'UTClassic.ClassicSniperRiflePickup'
	ReplacedWeaponPickupClasses(9)=Class'Onslaught.ONSAVRiLPickup'
	ReplacedWeaponPickupClasses(10)=Class'Onslaught.ONSMineLayerPickup'
	ReplacedWeaponPickupClasses(11)=Class'Onslaught.ONSGrenadePickup'
	WeaponPickupClasses(0)=Class'UTCompvBoM.NewNet_ShockRiflePickup'
	WeaponPickupClasses(1)=Class'UTCompvBoM.NewNet_LinkGunPickup'
	WeaponPickupClasses(2)=Class'UTCompvBoM.NewNet_MiniGunPickup'
	WeaponPickupClasses(3)=Class'UTCompvBoM.NewNet_FlakCannonPickup'
	WeaponPickupClasses(4)=Class'UTCompvBoM.NewNet_RocketLauncherPickup'
	WeaponPickupClasses(5)=Class'UTCompvBoM.NewNet_SniperRiflePickup'
	WeaponPickupClasses(6)=Class'UTCompvBoM.NewNet_BioRiflePickup'
	WeaponPickupClasses(7)=Class'UTCompvBoM.NewNet_AssaultRiflePickup'
	WeaponPickupClasses(8)=Class'UTCompvBoM.NewNet_ClassicSniperRiflePickup'
	WeaponPickupClasses(9)=Class'UTCompvBoM.NewNet_ONSAVRiLPickup'
	WeaponPickupClasses(10)=Class'UTCompvBoM.NewNet_ONSMineLayerPickup'
	WeaponPickupClasses(11)=Class'UTCompvBoM.NewNet_ONSGrenadePickup'
	WeaponPickupClassNames(0)="UTCompvBoM.NewNet_ShockRiflePickup"
	WeaponPickupClassNames(1)="UTCompvBoM.NewNet_LinkGunPickup"
	WeaponPickupClassNames(2)="UTCompvBoM.NewNet_MiniGunPickup"
	WeaponPickupClassNames(3)="UTCompvBoM.NewNet_FlakCannonPickup"
	WeaponPickupClassNames(4)="UTCompvBoM.NewNet_RocketLauncherPickup"
	WeaponPickupClassNames(5)="UTCompvBoM.NewNet_SniperRiflePickup"
	WeaponPickupClassNames(6)="UTCompvBoM.NewNet_BioRiflePickup"
	WeaponPickupClassNames(7)="UTCompvBoM.NewNet_AssaultRiflePickup"
	WeaponPickupClassNames(8)="UTCompvBoM.NewNet_ClassicSniperRiflePickup"
	WeaponPickupClassNames(9)="UTCompvBoM.NewNet_ONSAVRiLPickup"
	WeaponPickupClassNames(10)="UTCompvBoM.NewNet_ONSMineLayerPickup"
	WeaponPickupClassNames(11)="UTCompvBoM.NewNet_ONSGrenadePickup"
	bAddToServerPackages=True
	FriendlyName="UTComp Version BoM"
	Description="A mutator for warmup, brightskins, hitsounds, and various other features."
	bNetTemporary=True
	bAlwaysRelevant=True
	RemoteRole=ROLE_SimulatedProxy
}
