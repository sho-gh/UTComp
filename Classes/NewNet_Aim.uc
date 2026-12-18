// Aim helpers for the hitscan weapons: shots fire where the crosshair is.
// After WSUTComp V31/V32 (f65dab8, 999983b, https://github.com/zenakuten/WSUTComp).
//
// The 3369 engine looks sin/cos up in a table with one entry per 4 rotation units
// (65536 units are a full turn). Its camera is drawn at the view angle rounded UP to
// a multiple of 4, while Vector() rounds DOWN, so a shot could land up to 4 units
// (about 0.02 degrees) down and left of the crosshair. 3374-RC3 computes both
// exactly; earlier 3374 previews still use the table (measured on Preview 17).
//
// - ScreenAim: on a player's own machine that uses the table, the angle the camera
//   is drawn at. This is the aim the hitscan weapons send to the server and trace
//   locally.
// - AimVector: Vector(R) computed exactly, so a server that uses the table fires
//   exactly along the angle the player sent, whatever version the player has.
//   (WSUTComp rounds to the nearest multiple of 4 there instead, which leaves
//   players on exact engines up to 2 units off.)
class NewNet_Aim extends Object
    abstract;

// True on engines whose sin/cos table steps every 4 rotation units: 3369 and the
// 3374 previews before RC3. Tested directly rather than by version number (WSUTComp
// uses EngineVersion < 3374, which misses those previews): with the table, a yaw of
// 1 unit gives the same direction as 0, straight along X.
static function bool IsLegacyTrig()
{
    local rotator R;

    R.Yaw = 1;
    return Vector(R).Y == 0.0;
}

// Aim as drawn on this machine's screen: with the table, rounded up to a multiple of
// 4 for a player who is looking through this machine's camera; otherwise unchanged
// (bots, remote players on a server, players on 3374-RC3 or later).
static function rotator ScreenAim(Controller C, rotator Aim)
{
    if (PlayerController(C) != None && Viewport(PlayerController(C).Player) != None
        && IsLegacyTrig())
    {
        Aim.Pitch = (Aim.Pitch + 3) & ~3;
        Aim.Yaw = (Aim.Yaw + 3) & ~3;
    }
    return Aim;
}

// Vector(R) without the 3369 table's rounding (same axes as Vector()).
static function vector AimVector(rotator R)
{
    local float Pitch, Yaw, CosPitch;
    local vector V;

    Pitch = R.Pitch * PI / 32768.0;
    Yaw = R.Yaw * PI / 32768.0;
    CosPitch = Cos(Pitch);
    V.X = CosPitch * Cos(Yaw);
    V.Y = CosPitch * Sin(Yaw);
    V.Z = Sin(Pitch);
    return V;
}
