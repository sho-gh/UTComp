class UTComp_SuperShockBeamFire extends SuperShockBeamFire;

var() class<DamageType> DamageTypeHeadShot;
var() float HeadShotRadius;

// Holds the server's InstaFireRate setting; found on first use.
var UTComp_ServerReplicationInfo RepInfo;

simulated function bool AllowMultiHit()
{
    return true;
}

// Seconds between shots: the server's InstaFireRate setting, or the default
// FireRate (0.70) until the setting has reached this game. This runs on the
// server and on the shooter's own game, so both use the same rate.
function float GetInstaFireRate()
{
    if (RepInfo != None && RepInfo.bDeleteMe)
        RepInfo = None;
    if (RepInfo == None && Weapon != None)
        foreach Weapon.DynamicActors(class'UTComp_ServerReplicationInfo', RepInfo)
            break;
    if (RepInfo != None && RepInfo.InstaFireRate > 0)
        return RepInfo.InstaFireRate;
    return default.FireRate;
}

event ModeDoFire()
{
    local UTComp_PRI uPRI;

    FireRate = GetInstaFireRate();

    if(weapon.owner.IsA('xPawn') && xPawn(Weapon.Owner).Controller!=None)
    {
        uPRI=class'UTComp_Util'.static.GetUTCompPRIFor(xPawn(Weapon.Owner).Controller);
        if(uPRI!=None)
            uPRI.NormalWepStatsPrim[1]+=1;
    }

    Super.ModeDoFire();
}

defaultproperties
{
	DamageTypeHeadShot=Class'UTCompvBoM.UTComp_SSRHeadshot'
	HeadShotRadius=7.000000
	FireRate=0.700000
}
