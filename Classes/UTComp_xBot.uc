class UTComp_xBot extends xBot;

function SetPawnClass(string inClass, string inCharacter)
{
    local class<UTComp_xPawn> pClass;

    if ( inClass != "" )
	{
		pClass = class<UTComp_xPawn>(DynamicLoadObject(inClass, class'Class'));
		if (pClass != None)
			PawnClass = pClass;
	}
    PawnSetupRecord = class'xUtil'.static.FindPlayerRecord(inCharacter);
    PlayerReplicationInfo.SetCharacterName(inCharacter);
}

// See BS_xPlayer.Destroyed
simulated function Destroyed()
{
    local PlayerReplicationInfo PRI;

    if(Role == ROLE_Authority)
        PRI = PlayerReplicationInfo;
    Super.Destroyed();
    class'BS_xPlayer'.static.DestroyUTCompReplicationInfos(PRI);
}

defaultproperties
{
}
