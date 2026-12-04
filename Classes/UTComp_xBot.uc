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
    local LinkedReplicationInfo LPRI;

    if(Role == ROLE_Authority && PlayerReplicationInfo != None)
        LPRI = PlayerReplicationInfo.CustomReplicationInfo;
    Super.Destroyed();
    class'BS_xPlayer'.static.DestroyLinkedReplicationInfos(LPRI);
}

defaultproperties
{
}
