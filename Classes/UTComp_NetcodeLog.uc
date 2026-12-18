//-----------------------------------------------------------
// The netcode debug log: the enhanced netcode's Instagib rifle (SSR) shots, for
// looking into unregs and ghost kills.
//
// One file per map in UT2004\UserLogs (FileLog only writes there), named
// UTCompNetcode_<map>_<date>_<time> on a player's machine and
// UTCompNetcode_<port>_<map>_<date>_<time> on a server. A file is .tmp while
// the map runs and becomes .log when it is closed at the map change. Nothing
// deletes old files.
//
// - Players: F5 > Misc > "Enable Netcode Debug Log" (UTComp_ClientSettings.
//   bNetcodeDebugLog). Their own shots, the server's verdict on each (sent to
//   them only, see BS_xPlayer.ClientNetcodeVerdict) and the hits on them.
// - Servers: MutUTComp.NetcodeDebugLog (WebAdmin): 1 = problems only, 2 = every
//   shot, with a summary per player at the end of the map.
//
// NewNet_SuperShockBeamFire.ReportShot and NewNet_SuperShockRifle.ReportRefused
// decide what happened to a shot; this class writes and counts it.
//-----------------------------------------------------------
class UTComp_NetcodeLog extends FileLog;

// Problem flags of a shot. The shooter's game gets them with the verdict.
const PROB_UNREG = 1;     // the shooter's game showed a hit; the server's check missed that player
const PROB_GHOSTHIT = 2;  // the shooter's game showed a miss; the server's check hit a player
const PROB_REFUSED = 4;   // the server didn't fire the shot
const PROB_SERVERAIM = 8; // the server fired with its own aim, not one the shooter's game sent
const PROB_CAPPED = 16;   // the shooter's ping was above the rewind limit
const PROB_COVER = 32;    // a player it hit was behind cover where they really were

var bool bServer;        // the server's log (else a player's)
var byte Detail;         // server: 1 = problems only, 2 = every shot
var string FileName;     // as opened, without the extension
var MutUTComp Mut;       // server: for the settings in the header
var bool bHeaderWritten; // server: the header waits for the game speed (see OpenServer)

// Server: counts per player for the summary at the end of the map
struct PlayerCounts
{
    var PlayerReplicationInfo PRI;
    var string Name;
    var int Shots, Hits, Unregs, GhostHits, Refused, ServerAim, Capped, CoverHits;
    var int PingSum, PingMax, LossMax, GhostMax;
    var int NetSpeed, NetSpeedMin, NetSpeedMax; // the server's netspeed for this player: latest, lowest, highest
};
var array<PlayerCounts> Counts;

// Player: counts for the summary, and the shots still waiting for a verdict
var int ShotCount, Verdicts, Unregs, GhostHits, Refused, ServerAim, Capped, NoVerdict;
var int HitsTaken, HitsTakenCover;
var int Deaths, DeadShots;  // deaths, and shots still waiting for a verdict when one came
var array<int> PendingShot;
var array<byte> PendingStamp;

// What the server found for one shot (see ShotLine)
struct ShotFacts
{
    var byte Stamp;                // the time stamp the shooter's game sent
    var int PingMs, Loss;          // the shooter's ping (ms) and packet loss (%)
    var int RewindMs, RetryMs, HeldMs; // real ms: the rewind used, the retry in it, the time held back
    var bool bClientAim, bClientEye;   // fired along the client's aim, from the client's eye
    var bool bBelievesHit;         // the shooter's game showed a hit, on Believed
    var Actor Believed;
    var Actor Hit;                 // what the check hit first
    var int Ghost;                 // if Hit is a player: uu between the rewound hit and the player
    var bool bCover;               // if Hit is a player: behind cover where they really were
    var int MissedBy;              // -1, or how far the beam passed from Believed's middle (uu)
    var int MissSide, MissHeight;  // where: sideways, and above (+) or below (-), where it came closest to their upright axis
    var int TargetRadius, TargetHeight; // Believed's collision radius and half-height then (smaller when crouched)
    var bool bTargetInAir;         // Believed was in the air then (a jump, dodge or fall)
    var int TargetPingMs, TargetLoss;  // TargetPingMs -1, or Believed's ping (ms) and packet loss (%) on an unreg
    var string Behind;             // the players hit behind Hit (pass-through)
    var string BehindForPlayer;    // the same without the ghost distances, for the shooter's log
    var byte Problems;             // PROB_ flags
};

// Most shots kept waiting for a verdict; older ones count as without a verdict
const MAX_PENDING = 32;

//==========================
// Opening and closing
//==========================

// The server's log for this map. Detail: 1 = problems only, 2 = every shot.
// The header waits a second, or for the first line before that: mutators
// listed after UTComp (such as Game Speed) set the game up after this runs.
function OpenServer(MutUTComp M, byte NewDetail)
{
    bServer = true;
    Mut = M;
    Detail = NewDetail;
    FileName = "UTCompNetcode_" $ Level.Game.GetServerPort() $ "_" $ MapFileName(Level) $ "_" $ DateStamp(Level);
    OpenLog(FileName, "log");
    SetTimer(1.0, false);
}

function Timer()
{
    WriteServerHeader();
}

// The NewNet history and the shooter's ping are counted in game time, which runs
// Level.TimeDilation (1.1 x game speed) times as fast as real time; the log
// gives real ms, as the scoreboard does
function WriteServerHeader()
{
    local string S;
    local float TD, Limit;

    if (bHeaderWritten)
        return;
    bHeaderWritten = true;
    TD = FMax(Level.TimeDilation, 0.01);

    Logf("UTComp netcode debug log (server), " $ PackageName() $ ", engine " $ Level.EngineVersion);
    S = "Map " $ MapFileName(Level) $ ", " $ DateText(Level);
    if (Level.Game.GameReplicationInfo != None)
        S = S $ ", server \"" $ Level.Game.GameReplicationInfo.ServerName $ "\"";
    Logf(S $ ", port " $ Level.Game.GetServerPort());
    if (Mut != None)
    {
        Limit = Mut.RewindLimit();
        Logf("Settings: game speed " $ Level.Game.GameSpeed $ " (game time runs " $ TD $ " x real time), rewind limit "
            $ MsOf(Limit / TD) $ " ms of real ping (" $ Limit $ " s of game time), SSR fire rate " $ Mut.InstaFireRate
            $ " s of game time, pass-through " $ Mut.bSSRPassThrough $ ", move updates every " $ MsOf(Mut.NetMoveDelta)
            $ " ms (0 = stock), slope clearance " $ Mut.SlopeClearance $ ", server tick rate "
            $ ConsoleCommand("get IpDrv.TcpNetDriver NetServerMaxTickRate") $ ", netspeed " $ Mut.MinNetSpeed
            $ " to " $ Mut.MaxNetSpeed $ " (UTComp), server MaxClientRate "
            $ ConsoleCommand("get IpDrv.TcpNetDriver MaxClientRate") $ ", MaxInternetClientRate "
            $ ConsoleCommand("get IpDrv.TcpNetDriver MaxInternetClientRate"));
    }
    if (Detail >= 2)
        Logf("Detail: every shot");
    else
        Logf("Detail: problems only (and a summary per player at the end)");
    WriteLegend();
    Logf("");
}

// A player's log for this map
function OpenClient(PlayerController PC)
{
    local string S;

    FileName = "UTCompNetcode_" $ MapFileName(Level) $ "_" $ DateStamp(Level);
    OpenLog(FileName, "log");

    Logf("UTComp netcode debug log (player), " $ PackageName() $ ", engine " $ Level.EngineVersion);
    S = "Map " $ MapFileName(Level) $ ", " $ DateText(Level);
    if (PC.GameReplicationInfo != None)
        S = S $ ", server \"" $ PC.GameReplicationInfo.ServerName $ "\"";
    Logf(S);
    S = "Player";
    if (PC.PlayerReplicationInfo != None)
        S = S $ " \"" $ PC.PlayerReplicationInfo.PlayerName $ "\"";
    // Only the netspeed at map start: a netspeed command during the map doesn't
    // show in Player.CurrentNetSpeed (the server's log has the server's value)
    if (PC.Player != None)
        S = S $ ", netspeed at map start " $ PC.Player.CurrentNetSpeed;
    if (class'BS_xPlayer'.static.UseNewNet())
        Logf(S $ ", enhanced netcode on");
    else
        Logf(S $ ", enhanced netcode OFF (F5 > Misc): shots aren't logged");
    Logf("SHOT = what this game sent; VERDICT = the server's check of that shot; HIT ON YOU = a shot that hit you.");
    WriteLegend(true);
    Logf("");
}

// bForPlayer: for a player's log, which has no ghost distances. A ghost distance
// is there on every normal hit, and players would read it as a problem.
function WriteLegend(optional bool bForPlayer)
{
    Logf("All ms are real time. ping = ms (as on the scoreboard); pl = packet loss %; rewind = how far back the server checked (ms); retry = the 10 ms retry that found the hit (ms);");
    Logf("held = ms the server held the shot back for the refire time; aim, eye = whether the client's aim and eye position were used;");
    Logf("saw = what the shooter's screen showed; hit = what the server's check hit; behind = what it hit behind the first (pass-through);");
    Logf("a player's name is in quotes; miss, nothing, wall and body are not. body = a dead body (body:\"name\" if the name is known); a dead body counts as no player;");
    if (!bForPlayer)
        Logf("ghost = uu between where a player was hit (rewound) and where they really were (normal on every hit: about how far they move in the shooter's ping);");
    Logf("missedby = uu between the beam and the centre of the player the shooter saw hit; side, height = where the beam passed that centre: sideways, and above (+) or below (-),");
    Logf("where it came closest to their upright axis; targetsize = their radius x half-height then (25x44 standing, 25x29 crouched); targetair = they were in the air (a jump, dodge or fall);");
    Logf("targetping, targetpl = on an unreg, the ping (ms) and packet loss (%) of the player the shooter saw hit;");
    Logf("cover = the player hit was behind cover where they really were: the spot hit, their centre and their eyes were all out of sight of where the beam started.");
    Logf("Problems: UNREG = the shooter saw a hit on a player, the server missed them; GHOSTHIT = the shooter saw a miss (or a dead body), the server hit a player;");
    Logf("REFUSED = the server didn't fire it; SERVERAIM = the server fired with its own aim; CAPPED = ping above the rewind limit; COVER = a player hit was behind cover.");
    if (bForPlayer)
        Logf("YOU DIED = the death message for you arrived; shots still waiting for a verdict then were never fired: the server had already removed your rifle.");
    else
        Logf("NETSPEED = the netspeed the server uses for a player: at their first logged shot, then when it changes.");
}

// Writes the summary and closes the file (.tmp becomes .log)
function Finish()
{
    if (bServer)
    {
        WriteServerHeader();
        WriteServerSummary();
    }
    else
        WriteClientSummary();
    Destroy(); // FileLog closes the file when destroyed
}

//==========================
// Server side
//==========================

// One shot checked by the server: counts it, and writes Line if it had a
// problem or the detail is "every shot"
// NetSpeed: the server's netspeed for the shooter (0 if unknown)
function ServerShot(PlayerReplicationInfo PRI, byte Problems, string Line, bool bHit, int PingMs, int Loss, int Ghost, int NetSpeed)
{
    local int i;

    i = CountsFor(PRI);
    if (i < 0)
        return;
    if (NetSpeed > 0 && NetSpeed != Counts[i].NetSpeed)
    {
        WriteServerHeader();
        if (Counts[i].NetSpeed == 0)
        {
            Logf(ClockText(Level) $ " NETSPEED " $ Quote(PRI.PlayerName) $ " " $ NetSpeed);
            Counts[i].NetSpeedMin = NetSpeed;
        }
        else
            Logf(ClockText(Level) $ " NETSPEED " $ Quote(PRI.PlayerName) $ " " $ NetSpeed $ " (was " $ Counts[i].NetSpeed $ ")");
        Counts[i].NetSpeed = NetSpeed;
        Counts[i].NetSpeedMin = Min(Counts[i].NetSpeedMin, NetSpeed);
        Counts[i].NetSpeedMax = Max(Counts[i].NetSpeedMax, NetSpeed);
    }
    Counts[i].Shots++;
    if (bHit)
        Counts[i].Hits++;
    if ((Problems & PROB_UNREG) != 0)
        Counts[i].Unregs++;
    if ((Problems & PROB_GHOSTHIT) != 0)
        Counts[i].GhostHits++;
    if ((Problems & PROB_SERVERAIM) != 0)
        Counts[i].ServerAim++;
    if ((Problems & PROB_CAPPED) != 0)
        Counts[i].Capped++;
    if ((Problems & PROB_COVER) != 0)
        Counts[i].CoverHits++;
    Counts[i].PingSum += PingMs;
    Counts[i].PingMax = Max(Counts[i].PingMax, PingMs);
    Counts[i].LossMax = Max(Counts[i].LossMax, Loss);
    Counts[i].GhostMax = Max(Counts[i].GhostMax, Ghost);

    if (Problems != 0 || Detail >= 2)
    {
        WriteServerHeader();
        Logf(Line);
    }
}

// A shot the server didn't fire. Always written.
function ServerRefused(PlayerReplicationInfo PRI, string Line)
{
    local int i;

    i = CountsFor(PRI);
    if (i >= 0)
        Counts[i].Refused++;
    WriteServerHeader();
    Logf(Line);
}

// The index of PRI's counts, added the first time
function int CountsFor(PlayerReplicationInfo PRI)
{
    local int i;

    if (PRI == None)
        return -1;
    for (i = 0; i < Counts.Length; i++)
        if (Counts[i].PRI == PRI)
        {
            Counts[i].Name = PRI.PlayerName; // the latest name
            return i;
        }
    Counts.Length = i + 1;
    Counts[i].PRI = PRI;
    Counts[i].Name = PRI.PlayerName;
    return i;
}

// " netspeed=N", or " netspeed min=N max=M" if it changed during the map
static function string NetSpeedText(int Low, int High)
{
    if (High <= 0)
        return "";
    if (Low == High)
        return " netspeed=" $ High;
    return " netspeed min=" $ Low $ " max=" $ High;
}

function WriteServerSummary()
{
    local int i, AvgPing;

    Logf("");
    Logf(ClockText(Level) $ " SUMMARY (players who fired a logged shot on this map)");
    for (i = 0; i < Counts.Length; i++)
    {
        AvgPing = 0;
        if (Counts[i].Shots > 0)
            AvgPing = Counts[i].PingSum / Counts[i].Shots;
        Logf("  " $ Quote(Counts[i].Name) $ ": shots=" $ Counts[i].Shots $ " hits=" $ Counts[i].Hits
            $ " unregs=" $ Counts[i].Unregs $ " ghosthits=" $ Counts[i].GhostHits $ " refused=" $ Counts[i].Refused
            $ " serveraim=" $ Counts[i].ServerAim $ " capped=" $ Counts[i].Capped $ " coverhits=" $ Counts[i].CoverHits
            $ " ping avg=" $ AvgPing $ " max=" $ Counts[i].PingMax $ " pl max=" $ Counts[i].LossMax
            $ " ghost max=" $ Counts[i].GhostMax $ NetSpeedText(Counts[i].NetSpeedMin, Counts[i].NetSpeedMax));
    }
}

//==========================
// Player side
//==========================

// A shot this game sent (NewNet_SuperShockRifle.NewNet_ClientStartFire)
function ClientShot(byte Stamp, rotator View, rotator Sent, bool bBelievesHit, Actor Believed, int PingMs, int Loss)
{
    local string S;

    ShotCount++;
    if (PendingShot.Length >= MAX_PENDING)
    {
        Logf(ClockText(Level) $ " NO VERDICT for shot #" $ PendingShot[0]);
        NoVerdict++;
        PendingShot.Remove(0, 1);
        PendingStamp.Remove(0, 1);
    }
    PendingShot[PendingShot.Length] = ShotCount;
    PendingStamp[PendingStamp.Length] = Stamp;

    S = ClockText(Level) $ " SHOT #" $ ShotCount $ " stamp=" $ Stamp $ " ping=" $ PingMs $ " pl=" $ Loss
        $ " view=" $ RotText(View) $ " sent=" $ RotText(Sent) $ " saw=";
    if (bBelievesHit)
        S = S $ ActorText(Believed);
    else
        S = S $ "miss";
    Logf(S);
}

// The server's verdict on a shot (see BS_xPlayer.ClientNetcodeVerdict)
function ClientVerdict(byte Stamp, byte Problems, string Line)
{
    local int i, n;
    local string Shot;

    // A shot the server fired with its own aim answers none of this game's shots
    Shot = "(no shot of yours)";
    if ((Problems & PROB_SERVERAIM) == 0)
    {
        for (i = 0; i < PendingShot.Length; i++)
            if (PendingStamp[i] == Stamp)
                break;
        if (i < PendingShot.Length)
        {
            for (n = 0; n < i; n++)
            {
                Logf(ClockText(Level) $ " NO VERDICT for shot #" $ PendingShot[n]);
                NoVerdict++;
            }
            Shot = "for shot #" $ PendingShot[i];
            PendingShot.Remove(0, i + 1);
            PendingStamp.Remove(0, i + 1);
        }
        else
            Shot = "(stamp " $ Stamp $ " matches no waiting shot)";
    }

    Verdicts++;
    if ((Problems & PROB_UNREG) != 0)
        Unregs++;
    if ((Problems & PROB_GHOSTHIT) != 0)
        GhostHits++;
    if ((Problems & PROB_REFUSED) != 0)
        Refused++;
    if ((Problems & PROB_SERVERAIM) != 0)
        ServerAim++;
    if ((Problems & PROB_CAPPED) != 0)
        Capped++;
    Logf(ClockText(Level) $ " VERDICT " $ Shot $ ": " $ Line);
}

// A shot that hit this player (see BS_xPlayer.ClientNetcodeHitBy)
function ClientHitBy(bool bCover, string Line)
{
    HitsTaken++;
    if (bCover)
        HitsTakenCover++;
    Logf(ClockText(Level) $ " HIT ON YOU: " $ Line);
}

// This player died (BS_xPlayer.ReceiveLocalizedMessage). The server removes a dead
// player's rifle at once, so a shot that reached it after the death (or was still
// held back for the refire time) is dropped and gets no verdict. Verdicts and the
// death message arrive in the order the server sent them, so every shot still
// waiting now is one of those.
function ClientDied(PlayerReplicationInfo Killer, bool bSuicide, Object DamageType)
{
    local int i;
    local string S;

    Deaths++;
    S = ClockText(Level) $ " YOU DIED";
    if (!bSuicide && Killer != None)
        S = S $ " killed by " $ Quote(PlayerName(Killer));
    else
        S = S $ " (no killer: suicide, a fall or the map)";
    if (DamageType != None)
        S = S $ " damage=" $ string(DamageType.Name);
    Logf(S);
    for (i = 0; i < PendingShot.Length; i++)
        Logf(ClockText(Level) $ " NO VERDICT for shot #" $ PendingShot[i] $ ": you were dead on the server before it was fired, so it never was");
    DeadShots += PendingShot.Length;
    PendingShot.Length = 0;
    PendingStamp.Length = 0;
}

function WriteClientSummary()
{
    NoVerdict += PendingShot.Length;
    Logf("");
    Logf(ClockText(Level) $ " SUMMARY shots=" $ ShotCount $ " verdicts=" $ Verdicts $ " unregs=" $ Unregs
        $ " ghosthits=" $ GhostHits $ " refused=" $ Refused $ " serveraim=" $ ServerAim $ " capped=" $ Capped
        $ " noverdict=" $ NoVerdict $ " hitsonyou=" $ HitsTaken $ " hitsonyoubehindcover=" $ HitsTakenCover
        $ " deaths=" $ Deaths $ " shotsafterdeath=" $ DeadShots);
}

//==========================
// Line text (static: the server builds a shooter's verdict even when its own
// log is off)
//==========================

// One shot checked by the server
// bForPlayer: for the shooter's log, without the ghost distances (see WriteLegend)
static function string ShotLine(LevelInfo L, PlayerReplicationInfo Shooter, ShotFacts F, optional bool bForPlayer)
{
    local string S;

    S = ClockText(L) $ " SHOT " $ Quote(PlayerName(Shooter)) $ " stamp=" $ F.Stamp $ " ping=" $ F.PingMs $ " pl=" $ F.Loss
        $ " rewind=" $ F.RewindMs;
    if (F.RetryMs != 0)
        S = S $ " retry=" $ F.RetryMs;
    if (F.HeldMs > 0)
        S = S $ " held=" $ F.HeldMs;
    S = S $ " aim=" $ ClientOrServer(F.bClientAim) $ " eye=" $ ClientOrServer(F.bClientEye);
    if (F.bClientAim)
    {
        if (!F.bBelievesHit)
            S = S $ " saw=miss";
        else if (F.Believed == None)
            S = S $ " saw=body"; // the shooter's game can't name a torn-off body to the server
        else
            S = S $ " saw=" $ SeenText(F.Believed);
    }
    S = S $ " hit=" $ ActorText(F.Hit);
    if (Pawn(F.Hit) != None && !IsDeadBody(F.Hit))
    {
        if (!bForPlayer)
            S = S $ " ghost=" $ F.Ghost;
        if (F.bCover)
            S = S $ " cover=yes";
    }
    if (F.MissedBy >= 0)
    {
        S = S $ " missedby=" $ F.MissedBy $ " side=" $ F.MissSide $ " height=" $ SignedText(F.MissHeight)
            $ " targetsize=" $ F.TargetRadius $ "x" $ F.TargetHeight;
        if (F.bTargetInAir)
            S = S $ " targetair=yes";
    }
    if (F.TargetPingMs >= 0)
        S = S $ " targetping=" $ F.TargetPingMs $ " targetpl=" $ F.TargetLoss;
    if (bForPlayer && F.BehindForPlayer != "")
        S = S $ " behind=" $ F.BehindForPlayer;
    else if (!bForPlayer && F.Behind != "")
        S = S $ " behind=" $ F.Behind;
    if (F.Problems != 0)
        S = S $ " PROBLEM=" $ ProblemText(F.Problems);
    return S;
}

// One player (or dead body) hit behind the first by a pass-through beam.
// bForPlayer: without the ghost distance (see WriteLegend).
static function string BehindText(Actor A, int Ghost, bool bCover, optional bool bForPlayer)
{
    local string S;

    S = ActorText(A);
    if (IsDeadBody(A))
        return S;
    if (!bForPlayer)
    {
        S = S $ "(ghost " $ Ghost;
        if (bCover)
            S = S $ ", cover";
        return S $ ")";
    }
    if (bCover)
        S = S $ "(cover)";
    return S;
}

// A shot the server didn't fire
static function string RefusedLine(LevelInfo L, PlayerReplicationInfo Shooter, byte Stamp, string Reason)
{
    local int PingMs;

    if (Shooter != None)
        PingMs = 4 * Shooter.Ping;
    return ClockText(L) $ " REFUSED " $ Quote(PlayerName(Shooter)) $ " stamp=" $ Stamp $ " ping=" $ PingMs
        $ " reason=\"" $ Reason $ "\" PROBLEM=" $ ProblemText(RefusedFlag());
}

// A shot that hit a player, for that player's log (no ghost distance: see WriteLegend)
static function string HitByLine(LevelInfo L, PlayerReplicationInfo Shooter, int PingMs, int RewindMs, bool bCover)
{
    local string S;

    S = ClockText(L) $ " by " $ Quote(PlayerName(Shooter)) $ " ping=" $ PingMs $ " rewind=" $ RewindMs;
    if (bCover)
        S = S $ " cover=yes";
    return S;
}

static function byte RefusedFlag()
{
    return byte(PROB_REFUSED);
}

// The problem flags of a checked shot. bSawPlayer: the shooter's game showed a hit
// on a player (not on a dead body); bBelievedFound: the check hit that player;
// bHitPlayer: the check hit a player (not just a dead body).
static function byte ShotProblems(bool bClientAim, bool bSawPlayer, bool bBelievedFound, bool bHitPlayer, bool bCapped, bool bCover)
{
    local int P;

    if (!bClientAim)
        P = P | PROB_SERVERAIM;
    // What the shooter's game showed belongs to this shot only if it sent the aim
    else if (bSawPlayer && !bBelievedFound)
        P = P | PROB_UNREG;
    else if (!bSawPlayer && bHitPlayer)
        P = P | PROB_GHOSTHIT;
    if (bCapped)
        P = P | PROB_CAPPED;
    if (bCover)
        P = P | PROB_COVER;
    return byte(P);
}

static function string ProblemText(byte Problems)
{
    local string S;

    if ((Problems & PROB_UNREG) != 0)
        S = S $ ",UNREG";
    if ((Problems & PROB_GHOSTHIT) != 0)
        S = S $ ",GHOSTHIT";
    if ((Problems & PROB_REFUSED) != 0)
        S = S $ ",REFUSED";
    if ((Problems & PROB_SERVERAIM) != 0)
        S = S $ ",SERVERAIM";
    if ((Problems & PROB_CAPPED) != 0)
        S = S $ ",CAPPED";
    if ((Problems & PROB_COVER) != 0)
        S = S $ ",COVER";
    return Mid(S, 1);
}

//==========================
// Helpers
//==========================

// Seconds to whole milliseconds, rounded
static function int MsOf(float Seconds)
{
    if (Seconds >= 0)
        return int(1000.0 * Seconds + 0.5);
    return -int(-1000.0 * Seconds + 0.5);
}

static function string ClientOrServer(bool bClient)
{
    if (bClient)
        return "client";
    return "server";
}

static function string PlayerName(PlayerReplicationInfo PRI)
{
    if (PRI == None)
        return "?";
    return PRI.PlayerName;
}

// What a beam hit: a player's name in quotes, or a word: nothing, wall, body (a
// dead body; body:"name" if the name is known) or the name of its class
static function string ActorText(Actor A)
{
    if (A == None)
        return "nothing";
    if (IsDeadBody(A))
    {
        if (Pawn(A).PlayerReplicationInfo != None)
            return "body:" $ Quote(Pawn(A).PlayerReplicationInfo.PlayerName);
        if (Pawn(A).OwnerName != "")
            return "body:" $ Quote(Pawn(A).OwnerName);
        return "body";
    }
    if (Pawn(A) != None && Pawn(A).PlayerReplicationInfo != None)
        return Quote(Pawn(A).PlayerReplicationInfo.PlayerName);
    if (A.bWorldGeometry)
        return "wall";
    return string(A.Class.Name);
}

// The player a shooter's game saw hit, by name, though they may have died on the
// server since (a dead pawn has no PlayerReplicationInfo there; OwnerName keeps the
// name)
static function string SeenText(Actor A)
{
    if (Pawn(A) != None && Pawn(A).PlayerReplicationInfo != None)
        return Quote(Pawn(A).PlayerReplicationInfo.PlayerName);
    if (Pawn(A) != None && Pawn(A).OwnerName != "")
        return Quote(Pawn(A).OwnerName);
    return ActorText(A);
}

// A dead body: a pawn that has died (torn off, or no health left). Beams still hit
// one: the server's check through its collision copy, a player's game its own copy,
// which that game can't name to the server once it is torn off.
static function bool IsDeadBody(Actor A)
{
    return Pawn(A) != None && (A.bTearOff || Pawn(A).Health <= 0);
}

// +N, -N or 0
static function string SignedText(int N)
{
    if (N > 0)
        return "+" $ N;
    return string(N);
}

static function string Quote(string S)
{
    return "\"" $ S $ "\"";
}

// A rotation as (pitch,yaw) in 0-65535
static function string RotText(rotator R)
{
    return "(" $ (R.Pitch & 65535) $ "," $ (R.Yaw & 65535) $ ")";
}

// hh:mm:ss.mmm, this machine's clock
static function string ClockText(LevelInfo L)
{
    return Two(L.Hour) $ ":" $ Two(L.Minute) $ ":" $ Two(L.Second) $ "." $ Right("00" $ L.Millisecond, 3);
}

// yyyy-mm-dd_hh-mm-ss, for file names
static function string DateStamp(LevelInfo L)
{
    return L.Year $ "-" $ Two(L.Month) $ "-" $ Two(L.Day) $ "_" $ Two(L.Hour) $ "-" $ Two(L.Minute) $ "-" $ Two(L.Second);
}

static function string DateText(LevelInfo L)
{
    return L.Year $ "-" $ Two(L.Month) $ "-" $ Two(L.Day) $ " " $ Two(L.Hour) $ ":" $ Two(L.Minute) $ ":" $ Two(L.Second);
}

static function string Two(int N)
{
    return Right("0" $ N, 2);
}

// The map's file name (for example DM-Rankin), with only letters, digits, - and _
static function string MapFileName(LevelInfo L)
{
    local string S, Out, C;
    local int i, A;

    S = string(L);
    if (InStr(S, ".") >= 0)
        S = Left(S, InStr(S, "."));
    for (i = 0; i < Len(S) && i < 64; i++)
    {
        C = Mid(S, i, 1);
        A = Asc(C);
        if ((A >= 48 && A <= 57) || (A >= 65 && A <= 90) || (A >= 97 && A <= 122) || A == 45 || A == 95)
            Out = Out $ C;
        else
            Out = Out $ "-";
    }
    return Out;
}

// The name of this package, for example "UTCompSHOv2"
static function string PackageName()
{
    local string S;

    S = string(default.Class);
    return Left(S, InStr(S, "."));
}

defaultproperties
{
    RemoteRole=ROLE_None
}
