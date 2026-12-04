//-----------------------------------------------------------
//
//-----------------------------------------------------------
class TimeStamp_Controller extends Controller;

var int timestamp;
var bool odd;

// MutUTComp.SetPawnStamp creates this controller and its pawn.

// The stock GameEnded and RoundEnded states unpossess the pawn and destroy a
// controller that isn't a player, and the reset between rounds then destroys the
// pawn. The timestamp pawn must keep running, so these states do nothing.
state GameEnded
{
ignores SeePlayer, HearNoise, KilledBy, NotifyBump, HitWall, NotifyPhysicsVolumeChange, NotifyHeadVolumeChange, Falling, TakeDamage, ReceiveWarning;

    function BeginState()
    {
    }
}

state RoundEnded
{
ignores SeePlayer, HearNoise, KilledBy, NotifyBump, HitWall, NotifyPhysicsVolumeChange, NotifyHeadVolumeChange, Falling, TakeDamage, ReceiveWarning;

    function BeginState()
    {
    }
}

defaultproperties
{
	PawnClass=Class'UTCompvBoM.TimeStamp_Pawn'
}
