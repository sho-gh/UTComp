class UTComp_xPawn extends ModernPawn;

//#exec texture import File=textures\purpmark.dds Name=PurpleMarker


var array<Material> SavedSkins;
var bool bSkinsSaved;
var color SavedColor, ShieldColor, linkcolor, shockcolor, lgcolor;
var bool bShieldActive, bLinkActive, bShockActive, bLGActive, overlayactive, beffectscleared;
var PlayerController LocalPC;
var PlayerController Pc;
var bool bWeaponsLocked;


var UTComp_ServerReplicationInfo RepInfo;
var color BrightSkinColors[8];

var byte oldteam;

var EDoubleClickDir OldDodgeDir;
var int MultiDodgesRemaining;

// Steep slope clearance (see ApplySlopeClearance)
var vector SlopeNormal;
var UTComp_SlopeClearance SlopeHelper;

// UpdateEyeHeight related
var float OldBaseEyeHeight;
var float EyeHeightOffset;
var vector OldLocation;

// Push Grace: the pushes (velocity changes from hits) this pawn got lately, recorded by
// AddVelocity and read by MutUTComp.IsReasonableFireStart. Pushes less than
// PUSH_BURST_GAP apart count as one burst: when it started, when the latest push came
// and the sum of their sizes (uu/s). Server only in practice: only it applies damage.
// Not replicated. From WSUTComp (Calypto), GPLv3.
var float NewNetPushStart, NewNetPushLast, NewNetPushSpeed;
const PUSH_BURST_GAP = 0.5;

replication
{
  reliable if (Role==ROLE_Authority)
     MultiDodgesRemaining;

  unreliable if (Role==Role_authority)
     bShieldActive, bLinkActive, bShockActive, bLGactive, overlayActive;
}

simulated event PostNetBeginPlay()
{
    super.PostNetBeginPlay();
    OldBaseEyeHeight = default.BaseEyeHeight;
    OldLocation = Location;
}

function int ShieldAbsorb( int dam )
{
   if(RepInfo==None || RepInfo.bShieldFix)
       return NewShieldAbsorb(dam);
   return Super.ShieldAbsorb(dam);
}

function int NewShieldAbsorb(int dam)
{
	local float Big,Small, Absorbed, remaining, Damage;

    damage = dam;

    if ( ShieldStrength == 0 )
    {
        return damage;
    }
	SetOverlayMaterial( ShieldHitMat, ShieldHitMatTime, false );
	PlaySound(sound'WeaponSounds.ArmorHit', SLOT_Pain,2*TransientSoundVolume,,400);

    Small=SmallShieldStrength;
    Big = ShieldStrength-Small;

    //Absorb 100% of shield above 100
    if ( ShieldStrength > 100 )
    {
		Absorbed = ShieldStrength - 100;
		if ( Absorbed >= damage )
		{
			ShieldStrength -= damage;
			return 0;
		}
		else
		{
            ShieldStrength = 100;
			damage -= Absorbed;
		}
	}
    //Absorb 75% of remaining damage to Big Shield
	if(Big > 0)
	{
	    if(Big >= round(0.75*Damage))
	    {
            absorbed = round(0.75*damage);
            ShieldStrength-= absorbed;
            Damage-=absorbed;
            if(ShieldStrength < SmallShieldStrength)
	            SmallShieldStrength = ShieldStrength;
	        return Damage;
	    }
	    else
	    {
	        Absorbed = ShieldStrength - SmallShieldStrength;
	        Remaining = round(Absorbed*0.3333333);
            ShieldStrength = SmallShieldStrength;
            damage-=Absorbed;
            damage-=Remaining;
        }
	}
	//Absorb 50% of remaining damage to Small Shield
	if(SmallShieldStrength >= round(0.5*damage))
	{
         absorbed = round(0.5*damage);
         ShieldStrength-=absorbed;
         Damage-=Absorbed;
         SmallShieldStrength = ShieldStrength;

         return Damage + Remaining;
    }
    else
    {
        Damage-=ShieldStrength;
        ShieldStrength=0;
        SmallShieldStrength=0;

        return Damage + Remaining;
    }
}


event Landed(vector HitNormal)
{
    super.Landed(HitNormal);
    // RepInfo can still be None on a client early in a map. 0 is what the unguarded
    // read gave then, with an Accessed None in the log.
    if (RepInfo != None)
        MultiDodgesRemaining = RepInfo.MaxMultiDodges;
    else
        MultiDodgesRemaining = 0;
}

simulated function UpdatePrecacheMaterials()
{
	Level.AddPrecacheMaterial(Material'UTCompvBoM.PurpleMarker');
	Super.UpdatePrecacheMaterials();
}

/* --- changed from xPawn's GetTeamNum() to get rid of a bug when
    getting team number in a vehicle client-side ---*/

simulated function int GetTeamNum()
{
    if ( Controller != None )
		return Controller.GetTeamNum();
	if ( (DrivenVehicle != None) && (DrivenVehicle.Controller != None) )
		return DrivenVehicle.Controller.GetTeamNum();
	if ( OldController != None )
		return OldController.GetTeamNum();
    if( PlayerReplicationInfo == none)
	{
        if(DrivenVehicle!=None)
            return DrivenVehicle.GetTeamNum();
        return 255;
	}
	if(PlayerReplicationInfo.Team==None)
        return 255;
    return PlayerReplicationInfo.Team.TeamIndex;
}

simulated function TickFX(float DeltaTime)
{
	local int i,NumSkins;
	local int colormode;

    if ( SimHitFxTicker != HitFxTicker )
    {
        ProcessHitFX();
    }

	if(bInvis && !bOldInvis) // Going invisible
	{
		if ( Left(string(Skins[0]),21) ~= "UT2004PlayerSkins.Xan" )
			Skins[2] = Material(DynamicLoadObject("UT2004PlayerSkins.XanMk3V2_abdomen", class'Material'));

		// Save the 'real' non-invis skin
		NumSkins = Clamp(Skins.Length,2,4);

		for ( i=0; i<NumSkins; i++ )
		{
			RealSkins[i] = Skins[i];
			Skins[i] = InvisMaterial;
		}

		// Remove/disallow projectors on invisible people
		Projectors.Remove(0, Projectors.Length);
		bAcceptsProjectors = false;

		// Invisible - no shadow
		if(PlayerShadow != None)
			PlayerShadow.bShadowActive = false;

		// No giveaway flames either
		RemoveFlamingEffects();
	}
	else if(!bInvis && bOldInvis) // Going visible
	{
		NumSkins = Clamp(Skins.Length,2,4);

		for ( i=0; i<NumSkins; i++ )
			Skins[i] = RealSkins[i];

		bAcceptsProjectors = Default.bAcceptsProjectors;

		if(PlayerShadow != None)
			PlayerShadow.bShadowActive = true;
	}

	bOldInvis = bInvis;

    bDrawCorona = ( !bNoCoronas && !bInvis && (Level.NetMode != NM_DedicatedServer)	&& !bPlayedDeath && (Level.GRI != None) && Level.GRI.bAllowPlayerLights
					&& (PlayerReplicationInfo != None) && Min(RepInfo.EnableBrightSkinsMode, FindSkinMode()) < 3);


	if ( bDrawCorona && (PlayerReplicationInfo.Team != None) )
	{
	    ColorMode=GetColorMode();
        if(ColorMode==0)
		    Texture = Texture'xEffects.GoldGlow';
		else if (ColorMode==1)
		    texture = texture'RedMarker_t';
		else if(ColorMode==2)
            texture = texture'BlueMarker_t';
        else if(ColorMode==3)
            texture = texture'UTCompvBoM.PurpleMarker';
        else if ( PlayerReplicationInfo.Team.TeamIndex == 0 )
			texture = Texture'RedMarker_t';
		else
			Texture = Texture'BlueMarker_t';
	}
}

simulated function string GetDefaultCharacter()
{
    local int i;
    if(Level.NetMode==NM_DedicatedServer)
        return placedcharactername;

    if(!PawnIsEnemyOrBlue(True))
    {
        for(i=0; i<class'UTComp_ClientSettings'.static.Get().ClanSkins.Length; i++)
            if(PlayerReplicationInfo!=None && InStrNonCaseSensitive(PlayerReplicationInfo.PlayerName, class'UTComp_ClientSettings'.static.Get().ClanSkins[i].PlayerName))
                return IsAcceptable(class'UTComp_ClientSettings'.static.Get().ClanSkins[i].ModelName);
    }

    if(PawnIsEnemyOrBlue(class'UTComp_ClientSettings'.static.Get().bEnemyBasedModels))
        return IsAcceptable(class'UTComp_ClientSettings'.static.Get().BlueEnemyModelName);
    else
        return IsAcceptable(class'UTComp_ClientSettings'.static.Get().RedTeammateModelName);
}

/* -- S2 in S -- */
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

simulated function bool ShouldForceModel()
{
   if(Level.NetMode==NM_DedicatedServer)
       return true;

   if(PawnIsEnemyOrBlue(class'UTComp_ClientSettings'.static.Get().bEnemyBasedModels))
       return class'UTComp_ClientSettings'.static.Get().bBlueEnemyModelsForced;
   else
       return class'UTComp_ClientSettings'.static.Get().bRedTeammateModelsForced;
}

/*  Includes all default characters as of ECE release  */
simulated static function string IsAcceptable(string S)
{
    if (S~="Abaddon");
    else if (S~="Ambrosia");
    else if (S~="Annika");
    else if (S~="Arclite");
    else if (S~="Aryss");
    else if (S~="Asp");
    else if (S~="Axon");
    else if (S~="Azure");
    else if (S~="Baird");
    else if (S~="Barktooth");
    else if (S~="BlackJack");
    else if (S~="Brock");
    else if (S~="Brutalis");
    else if (S~="Cannonball");
    else if (S~="Cathode");
    else if (S~="ClanLord");
    else if (S~="Cleopatra");
    else if (S~="Cobalt");
    else if (S~="Corrosion");
    else if (S~="Cyclops");
    else if (S~="Damarus");
    else if (S~="Diva");
    else if (S~="Divisor");
    else if (S~="Domina");
    else if (S~="Dominator");
    else if (S~="Drekorig");
    else if (S~="Enigma");
    else if (S~="Faraleth");
    else if (S~="Fate");
    else if (S~="Frostbite");
    else if (S~="Gaargod");
    else if (S~="Garrett");
    else if (S~="Gkublok");
    else if (S~="Gorge");
    else if (S~="Greith");
    else if (S~="Guardian");
    else if (S~="Harlequin");
    else if (S~="Horus");
    else if (S~="Hyena");
    else if (S~="Jakob");
    else if (S~="Kaela");
    else if (S~="Kane");
    else if (S~="Karag");
    else if (S~="Komek");
    else if (S~="Kraagesh");
    else if (S~="Kragoth");
    else if (S~="Lauren");
    else if (S~="Lilith");
    else if (S~="Makreth");
    else if (S~="Malcolm");
    else if (S~="Mandible");
    else if (S~="Matrix");
    else if (S~="Mekkor");
    else if (S~="Memphis");
    else if (S~="Mokara");
    else if (S~="Motig");
    else if (S~="Mr.Crow");
    else if (S~="Nebri");
    else if (S~="Ophelia");
    else if (S~="Othello");
    else if (S~="Outlaw");
    else if (S~="Prism");
    else if (S~="Rae");
    else if (S~="Rapier");
    else if (S~="Ravage");
    else if (S~="Reinha");
    else if (S~="Remus");
    else if (S~="Renegade");
    else if (S~="Riker");
    else if (S~="Roc");
    else if (S~="Romulus");
    else if (S~="Rylisa");
    else if (S~="Sapphire");
    else if (S~="Satin");
    else if (S~="Scarab");
    else if (S~="Selig");
    else if (S~="Siren");
    else if (S~="Skakruk");
    else if (S~="Skrilax");
    else if (S~="Subversa");
    else if (S~="Syzygy");
    else if (S~="Tamika");
    else if (S~="Thannis");
    else if (S~="Torch");
    else if (S~="Thorax");
    else if (S~="Virus");
    else if (S~="Widowmaker");
    else if (S~="Wraith");
    else if (S~="Xan");
    else if (S~="Zarina");
    else return "Jakob";

    return S;
}

simulated function Tick(float DeltaTime)
{
    local UTComp_PRI uPRI;

    if(RepInfo==None)
        foreach DynamicActors(Class'UTComp_ServerReplicationInfo', RepInfo)
            break;
    super.Tick(DeltaTime);

    if(Level.NetMode==NM_DedicatedServer)
    {
        return;
    }
    if(LocalPC==None)
        LocalPC=Level.GetLocalPlayerController();

    // OldTeam starts at 255, so the local player's first team recolours too: a joining
    // player's client often colours pawns before the player's own team arrives (the 255
    // start is from WSUTComp, dedeea7). Only after Setup has coloured this pawn: before that,
    // ColorSkins would save the default skins and later put them on the real model.
    if(LocalPC!=None && LocalPC.PlayerReplicationInfo != none && LocalPC.PlayerReplicationInfo.Team!=None && LocalPC.PlayerReplicationInfo.Team.TeamIndex!=OldTeam && bSkinsSaved)
    {
        ColorSkins();
    }
    if(LocalPC!=None && LocalPC.PlayerReplicationInfo!=None && LocalPC.PlayerReplicationInfo.bOnlySpectator)
    {
        uPRI=class'UTComp_Util'.static.GetUTCompPRI(LocalPC.PlayerReplicationInfo);
        if(uPRI!=None && uPRI.CoachTeam != 255)
            if(uPRI.CoachTeam!=GetTeamNum())
                 bNoTeamBeacon=True;
    }
    if((bEffectsCleared && !OverlayActive) || Skins.Length==0 || !Skins[0].IsA('Combiner') || !Combiner(skins[0]).Material2.IsA('ConstantColor'))
        return;
    else
        MakeOverlay();

}


/* -- manages the hit effects for skins
   really big hack necessitated by dx9 renderer -- */
simulated function MakeOverlay()
{
    if(!overlayActive)
    {
         if(ConstantColor(Combiner(Skins[0]).Material2).Color!=SavedColor)
         {
             ConstantColor(Combiner(Skins[0]).Material2).Color=SavedColor;
             OverlayMaterial=None;
             bEffectsCleared=True;
             return;
         }
    }
    if(bShieldActive)
    {
        if(ConstantColor(Combiner(Skins[0]).Material2).Color!=ShieldColor)
        {
            ConstantColor(Combiner(Skins[0]).Material2).Color=ShieldColor;
            bEffectsCleared=False;
        }
        return;
    }
    if(bLinkActive && ConstantColor(Combiner(Skins[0]).Material2).Color!=LinkColor)
    {
        ConstantColor(Combiner(Skins[0]).Material2).Color=LinkColor;
        bEffectsCleared=False;
    }
    else if(bShockActive && ConstantColor(Combiner(Skins[0]).Material2).Color!=ShockColor)
    {
        ConstantColor(Combiner(Skins[0]).Material2).Color=ShockColor;
        bEffectsCleared=False;
    }
    else if(bLGActive)
    {
        ConstantColor(Combiner(Skins[0]).Material2).Color=LGColor;
        bEffectsCleared=False;
    }
}

//ToDo -- move the overly timer to a separate timer class
simulated function SetOverlayMaterial( Material mat, float time, bool bOverride )
{
    if(RepInfo==None)
        foreach DynamicActors(Class'UTComp_ServerReplicationInfo', RepInfo)
            break;
    if(RepInfo!=None && RepInfo.EnableBrightSkinsMode == 3)
	{
        if(mat==Shader'XGameShaders.PlayerShaders.LinkHit')
        {
            if(!overlayactive || (OverlayActive && bLinkActive))
            {
                bLinkActive=True;
                overlayactive=true;
                SetTimer(0.150, false);
            }
        }
        else if(mat==Shader'UT2004Weapons.Shaders.ShockHitShader')
        {
           if(!overlayactive || (OverlayActive && bShockActive))
           {
               bShockActive=True;
               overlayactive=true;
               SetTimer(0.30, false);
           }
        }
        else if(mat==Shader'XGameShaders.PlayerShaders.LightningHit')
        {
            if(!overlayactive || (OverlayActive && bLGActive))
            {
                bLGActive=True;
                overlayactive=true;
                SetTimer(0.30, false);
            }
        }
        else if(mat==ShieldHitMat)
        {
            if(!overlayactive || (OverlayActive && bShieldActive))
            {
                bShieldActive=True;
                overlayactive=true;
                if(time==default.shieldhitmattime)
                    SetTimer(0.250, false);
                else
                    SetTimer(time*0.60, false);
            }
        }
        // Stock clears the overlay outright when it must stop showing, notably
        // xPawn.DeactivateSpawnProtection when a spawn-protected player fires: end the skin
        // flash with it, or MakeOverlay keeps painting ShieldColor until the timer. Inlined
        // because Timer isn't simulated; the pending timer is left alone (SetTimer here
        // would cancel the Dying state's Timer). From WSUTComp (Calypto), GPLv3.
        else if(mat==None && bOverride && overlayActive)
        {
            bShieldActive=False;
            bLinkActive=False;
            bShockActive=False;
            bLGActive=False;
            overlayActive=False;
        }
    }
    if ( Level.bDropDetail || Level.DetailMode == DM_Low)
		time *= 0.75;
	Super.SetOverlayMaterial(mat,time,bOverride);
}

function timer()
{
    bShieldActive=False;
    bShockActive=False;
    bLGactive=False;
    bLinkActive=False;
    overlayactive=false;
}

simulated function Setup(xUtil.PlayerRecord rec, optional bool bLoadNow)
{
    if ( (rec.Species == None)
       ||  (Level.NetMode==NM_DedicatedServer && class'DeathMatch'.default.bForceDefaultCharacter) || (Level.NetMode!= NM_DedicatedServer && ShouldForceModel()))
		    rec = class'xUtil'.static.FindPlayerRecord(GetDefaultCharacter());
    // check causes CPB skins to fuckup, erm?
    if(!Material(DynamicLoadObject(rec.BodySkinName, class'Material', true)).IsA('Texture') && !Material(DynamicLoadObject(rec.BodySkinName, class'Material', true)).IsA('FinalBlend'))
    {
        rec = class'xUtil'.static.FindPlayerRecord(class'UTComp_ClientSettings'.static.Get().FallbackCharacterName);
    }
    else if(!ShouldUseModel(Rec.DefaultName))
    {
        rec = class'xUtil'.static.FindPlayerRecord(class'UTComp_ClientSettings'.static.Get().FallbackCharacterName);
    }
    Species = rec.Species;
	RagdollOverride = rec.Ragdoll;
	if ( !Species.static.Setup(self,rec) )
	{
		rec = class'xUtil'.static.FindPlayerRecord(GetDefaultCharacter());
		if ( !Species.static.Setup(self,rec) )
			return;
	}
	ResetPhysicsBasedAnim();
	if(Level.NetMode==NM_DedicatedServer)
	    return;
    ColorSkins();
}


simulated function ColorSkins()
{
    local int i;

    if(Level.NetMode==NM_DedicatedServer)
        return;
    for(i=0; i<Skins.Length; i++)
    {
       if(!bSkinsSaved)
           SavedSkins[i]=Skins[i];
       Skins[i]=ChangeColorOfSkin(SavedSkins[i], i);
    }
    bSkinsSaved=True;

    if(LocalPC==None)
    {
        LocalPC=Level.GetLocalPlayerController();
    }
    //used for checking if the player changed teams mid-game
    if(LocalPC!=None && LocalPC.PlayerReplicationInfo !=None && LocalPC.PlayerReplicationInfo.Team!=None)
        oldTeam=LocalPC.PlayerReplicationInfo.Team.TeamIndex;
}

simulated function material ChangeColorOfSkin(material SkinToChange, byte SkinNum)
{
    local byte SkinMode;
    if(RepInfo==None)
        foreach DynamicActors(Class'UTComp_ServerReplicationInfo', RepInfo)
            break;

    if(RepInfo!=None && RepInfo.EnableBrightSkinsMode==0)
        return SkinToChange;

    if(RepInfo!=None)
        SkinMode=Min(RepInfo.EnableBrightSkinsMode, FindSkinMode());
    else
        SkinMode=FindSkinMode();
    switch(SkinMode)
    {
        case 1: bUnlit=False;
                return ChangeOnlyColor(SkinToChange);
        case 2: bUnlit=True;
                return ChangeColorAndBrightness(SkinToChange, SkinNum);
        case 3: bUnlit=True;
                return ChangeToUTCompSkin(SkinToChange, SkinNum);
    }
    return SkinToChange;
}

simulated function byte FindSkinMode()
{
    if(PawnIsEnemyOrBlue(class'UTComp_ClientSettings'.static.Get().bEnemyBasedSkins))
        return  class'UTComp_ClientSettings'.static.Get().ClientSkinModeBlueEnemy;
    else
        return  class'UTComp_ClientSettings'.static.Get().ClientSkinModeRedTeammate;
}

simulated function int GetColorMode()
{
    local int mode;
    mode=Min(RepInfo.EnableBrightSkinsMode, FindSkinMode());
    switch(mode)
    {
        case 2:  return GetColorModeBright();
        case 1:  return GetColorModeEpic();
    }
    return 255;
}

simulated function int GetColorModeBright()
{
    local int colormode;
    if(PawnIsEnemyOrBlue(class'UTComp_ClientSettings'.static.Get().bEnemyBasedSkins))
        ColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorBlueEnemy;
    else
        ColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorRedTeammate;
    return Colormode%4;
}

simulated function int GetColorModeEpic()
{
    local byte ColorMode;
    local byte OtherColorMode;

    if(PawnIsEnemyOrBlue(class'UTComp_ClientSettings'.static.Get().bEnemyBasedSkins))
    {
        ColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorBlueEnemy;
        OtherColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorRedTeammate;
    }
    else
    {
        ColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorRedTeammate;
        OtherColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorBlueEnemy;
    }
    if(ColorMode > 3)
        ColorMode-=4;
    if(OtherColorMode > 3)
        OtherColorMode-=4;
    switch ColorMode
    {
        case 0:  return 0;
        case 1:  return 1;
        case 2:  return 2;
        case 3: if(OtherColorMode<2)
                     return 2;
                 else
                     return 1;
    }
    return 255;
}

simulated function material ChangeOnlyColor(material SkinToChange)
{
    local byte ColorMode;
    local byte OtherColorMode;

    if(PawnIsEnemyOrBlue(class'UTComp_ClientSettings'.static.Get().bEnemyBasedSkins))
    {
        ColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorBlueEnemy;
        OtherColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorRedTeammate;
    }
    else
    {
        ColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorRedTeammate;
        OtherColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorBlueEnemy;
    }
    if(ColorMode > 3)
        ColorMode-=4;
    if(OtherColorMode > 3)
        OtherColorMode-=4;

    switch ColorMode
    {
        case 0:  return MakeDMSkin(SkinToChange);
        case 1:  return MakeRedSkin(SkinToChange);
        case 2:  return MakeBlueSkin(SkinToChange);
        case 3:  if(OtherColorMode<2)
                     return MakeBlueSkin(SkinToChange);
                 else
                     return MakeRedSkin(SkinToChange);
    }
    return SkinToChange;
}

simulated function material ChangeColorAndBrightness(material SkinToChange, int SkinNum)
{
    local byte ColorMode;

    if(PawnIsEnemyOrBlue(class'UTComp_ClientSettings'.static.Get().bEnemyBasedSkins))
        ColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorBlueEnemy;
    else
        ColorMode=class'UTComp_ClientSettings'.static.Get().PreferredSkinColorRedTeammate;
    switch ColorMode
    {
        case 0:  return MakeDMSkin(SkinToChange);  break;
        case 1:  return MakeRedSkin(SkinToChange); break;
        case 2:  return MakeBlueSkin(SkinToChange);  break;
        case 3:  return MakePurpleSkin(SkinToChange);  break;
        case 4:  if(SkinNum==1)
                    return MakeDMSkin(SkinToChange);
                 return MakeBrightDMSkin(SkinToChange);  break;
        case 5:  if(SkinNum==1)
                    return MakeRedSkin(SkinToChange);
                 return MakeBrightRedSkin(SkinToChange);  break;
        case 6:  if(SkinNum==1)
                    return MakeBlueSkin(SkinToChange);
                 return MakeBrightBlueSkin(SkinToChange);  break;
        case 7:  if(SkinNum==1)
                    return SkinToChange;
                 return MakeBrightPurpleSkin(SkinToChange); break;
    }
    return SkinToChange;
}

simulated function material ChangeToUTCompSkin(material SkinToChange, byte SkinNum)
{
    local Combiner C;
    local ConstantColor CC;

    if(SkinNum>0)
        return MakeDMSkin(SkinToChange);

    C=New(None)Class'Combiner';
    CC=New(None)Class'ConstantColor';

    C.CombineOperation=CO_Add;
    C.Material1=MakeDMSkin(SkinToChange);
    if(PawnIsEnemyOrBlue(class'UTComp_ClientSettings'.static.Get().bEnemyBasedSkins))
        CC.Color=MakeClanSkin(class'UTComp_ClientSettings'.static.Get().BlueEnemyUTCompSkinColor);
    else
        CC.Color=MakeClanSkin(class'UTComp_ClientSettings'.static.Get().RedTeammateUTCompSkinColor);

    SavedColor=CC.Color;
    C.Material2=CC;

    if(C!=None)
        return C;
    return SkinToChange;
}

simulated function color MakeClanSkin(color PreviousColor)
{
    local int i;
    if(RepInfo==None || (RepInfo.bEnableClanSkins && !PawnIsEnemyOrBlue(True)))
    {
        for(i=0; i<class'UTComp_ClientSettings'.static.Get().ClanSkins.Length && PlayerReplicationInfo !=None; i++)
            if(InStrNonCaseSensitive(PlayerReplicationInfo.PlayerName, class'UTComp_ClientSettings'.static.Get().ClanSkins[i].PlayerName))
            {
                PreviousColor=class'UTComp_ClientSettings'.static.Get().ClanSkins[i].PlayerColor;
                break;
            }
    }
    return PreviousColor;
}

simulated static function Material MakeDMSkin(material SkinToChange)
{
    local string S;
    local material ReturnMaterial;

    S=String(SkinToChange);

    if(Right(S, 2)~="_0" || Right(S, 2)~="_1")
        ReturnMaterial=Material(DynamicLoadObject(Left(S, Len(S)-2), class'Material', true));
    else if(Right(S, 3)~="_0B" || Right(S, 3)~="_1B")
    {
        S=Left(S, Len(S)-3);
        if(Left(S, 6)~="Bright")
            ReturnMaterial=Material(DynamicLoadObject(Right(S, Len(S)-6), class'Material', true));
    }
    if(ReturnMaterial!=None)
        return ReturnMaterial;
    else
        return SkinToChange;
}

simulated static function Material MakeRedSkin(material SkinToChange)
{
    local string SkinString;
    local Material MaterialToReturn;

    SkinString=String(SkinToChange);

    if(Right(SkinString, 3)~="_0B" || Right(SkinString, 3)~="_1B")
        MaterialToReturn=material(DynamicLoadObject(Left(SkinString, Len(SkinString)-3)$"_0B", class'Material', true));
    else if(Right(SkinString, 2)~="_0" || Right(SkinString, 2)~="_1")
    {
        if(Left(SkinString, 10)~="PlayerSkin")
            MaterialToReturn=material(DynamicLoadObject("Bright"$Left(SkinString, Len(SkinString)-2)$"_0B", class'Material', true));
        if(MaterialToReturn==None)
            MaterialToReturn=material(DynamicLoadObject(Left(SkinString, Len(SkinString)-2)$"_0", class'Material', true));
    }
    else
    {
        MaterialToReturn=Material(DynamicLoadObject("Bright"$SkinString$"_0B", class'Material', true));
        if(MaterialToReturn==None)
            MaterialToReturn=Material(DynamicLoadObject(SkinString$"_0", class'Material', true));
    }
    if(MaterialToReturn!=None)
        return MaterialToReturn;
    else
        return SkinToChange;
}

simulated static function Material MakeBlueSkin(material SkinToChange)
{
    local string SkinString;
    local Material MaterialToReturn;

    SkinString=String(SkinToChange);

    if(Right(SkinString, 3)~="_0B" || Right(SkinString, 3)~="_1B")
        MaterialToReturn=material(DynamicLoadObject(Left(SkinString, Len(SkinString)-3)$"_1B", class'Material', true));
    else if(Right(SkinString, 2)~="_0" || Right(SkinString, 2)~="_1")
    {
        if(Left(SkinString, 10)~="PlayerSkin")
            MaterialToReturn=material(DynamicLoadObject("Bright"$Left(SkinString, Len(SkinString)-2)$"_1B", class'Material', true));
        if(MaterialToReturn==None)
            MaterialToReturn=material(DynamicLoadObject(Left(SkinString, Len(SkinString)-2)$"_1", class'Material', true));
    }
    else
    {
        MaterialToReturn=Material(DynamicLoadObject("Bright"$SkinString$"_1B", class'Material', true));
        if(MaterialToReturn==None)
            MaterialToReturn=Material(DynamicLoadObject(SkinString$"_1", class'Material', true));
    }
    if(MaterialToReturn!=None)
        return MaterialToReturn;
    else
        return SkinToChange;
}

simulated function material MakePurpleSkin(material SkinToChange)
{
   local combiner C;
   local combiner C2;

   C=New(None)class'Combiner';
   C2=New(None)class'Combiner';
   C.CombineOperation=CO_Subtract;
   C.Material1=MakeRedSkin(SkinToChange);
   C.Material2=MakeBlueSkin(SkinToChange);
   C2.CombineOperation=CO_Add;
   C2.Material1=C;
   C2.Material2=C.Material1;

   if(C.Material1.IsA('Texture'))
       return C2;
   else
       return ChangeOnlyColor(SkinToChange);
}

simulated static function material MakeBrightDMSkin(material SkinToChange)
{
    local Combiner C;

    C=New(None)class'Combiner';
    C.CombineOperation=CO_Add;
    C.Material1=MakeDMSkin(SkinToChange);
    C.Material2=C.Material1;

    return C;
}

simulated static function material MakeBrightRedSkin(material SkinToChange)
{
    local Combiner C;
    C=New(None)Class'Combiner';

    C.Material1=MakeRedSkin(SkinToChange);
    C.Material2=C.Material1;
    C.CombineOperation=CO_Add;

    if(C.Material1.IsA('Texture'))
        return C;
    else
        return C.Material1;
}

simulated static function material MakeBrightBlueSkin(material SkinToChange)
{
    local Combiner C;
    C=New(None)Class'Combiner';

    C.Material1=MakeBlueSkin(SkinToChange);
    C.Material2=C.Material1;
    C.CombineOperation=CO_Add;

    if(C.Material1.IsA('Texture'))
        return C;
    else
        return C.Material1;
}

simulated function material MakeBrightPurpleSkin(material SkinToChange)
{
    local Combiner C;

    C=New(None)class'Combiner';
    C.CombineOperation=CO_Add;
    C.Material1=MakeRedSkin(SkinToChange);
    C.Material2=MakeBlueSkin(SkinToChange);
    if(C.Material1.IsA('Texture'))
        return C;
    else
        return ChangeOnlyColor(SkinToChange);
}



simulated function bool PawnIsEnemyOrBlue(bool bEnemyBased)
{
   local int LocalPlayerTeamNum;
   local int PawnTeamNum;

   if(LocalPC==None)
       LocalPC=Level.GetLocalPlayerController();
   LocalPlayerTeamNum=LocalPC.GetTeamNum();
   PawnTeamNum=GetTeamNum();

   if(PawnTeamNum==255)
   {
       if(Controller==None || PlayerController(Controller)==None || PlayerController(Controller) !=LocalPC)
           return true;
       return false;
   }
   if(bEnemyBased && LocalPC.PlayerReplicationInfo!=None &&(!LocalPC.PlayerReplicationInfo.bOnlySpectator) )
       return (PawnTeamNum!=LocalPlayerTeamNum);
   else
       return (PawnTeamNum==1);
}

simulated function color CapColor(color ColorToCap, optional int furthercap)
{
   ColorToCap.R=Min(ColorToCap.R, 128);
   ColorToCap.G=Min(ColorToCap.G, 128);
   ColorToCap.B=Min(ColorToCap.B, 128);
   if(furthercap != 0)
   {
      ColorToCap.R=Min(ColorToCap.R, furthercap);
      ColorToCap.G=Min(ColorToCap.G, furthercap);
      ColorToCap.B=Min(ColorToCap.B, furthercap);
   }
   return ColorToCap;
}

state dying
{
    simulated function BeginState()
    {
	    Super.BeginState();
     	AmbientSound = None;
    	DarkSkinMe();
    }
    simulated function DarkSkinMe()
    {
        if(Level.NetMode==NM_DedicatedServer || !class'UTComp_ClientSettings'.static.Get().benableDarkSkinning)
            return;
        if(Skins.Length >= 1 && Skins[0].IsA('Combiner'))
        {
           if(Combiner(Skins[0]).Material2==Combiner(Skins[0]).Material1 || Combiner(skins[0]).Material2.IsA('ConstantColor'))
               Combiner(Skins[0]).CombineOperation=CO_Use_Color_From_Material1;
        }
        OverlayMaterial=None;
        bUnlit=False;
        ambientGlow=0;
    }
}

simulated function bool ShouldUseModel(string S)
{
    local int i;
    for(i=0; i<class'UTComp_ClientSettings'.static.Get().DisallowedEnemyNames.Length; i++)
    {
        if(class'UTComp_ClientSettings'.static.Get().DisallowedEnemyNames[i]~=S)
            return false;
    }
    return true;
}

event UpdateEyeHeight( float DeltaTime )
{
    local vector Delta;

    if (BS_xPlayer(Controller) == none || BS_xPlayer(Controller).bUseNewEyeHeightAlgorithm == false) {
        super.UpdateEyeHeight(DeltaTime);
        return;
    }

    if ( Controller == None )
    {
        EyeHeight = 0;
        return;
    }
    if ( Level.NetMode == NM_DedicatedServer )
    {
        Eyeheight = BaseEyeheight;
        return;
    }
    if ( bTearOff )
    {
        EyeHeight = Default.BaseEyeheight;
        bUpdateEyeHeight = false;
        return;
    }

    if (Controller.WantsSmoothedView()) {
        Delta = Location - OldLocation;
        // remove lifts from the equation.
        if (Base != none)
            Delta -= DeltaTime * Base.Velocity;

        // Step detection heuristic
        if (Abs(Delta.Z) > DeltaTime * GroundSpeed)
            EyeHeightOffset += FClamp(Delta.Z, -MAXSTEPHEIGHT, MAXSTEPHEIGHT);
    }
    OldLocation = Location;

    if (Controller.WantsSmoothedView())
        EyeHeightOffset += BaseEyeHeight - OldBaseEyeHeight;
    OldBaseEyeHeight = BaseEyeHeight;

    EyeHeightOffset *= Exp(-10.0 * DeltaTime);
    EyeHeight = BaseEyeHeight - EyeHeightOffset;

    Controller.AdjustView(DeltaTime);
}

// Push Grace: notes each push, then applies it the stock way. The owning client only
// learns of a push from the server's position correction, about one round trip later,
// so a shot it fires meanwhile starts where it was before the push (see
// MutUTComp.IsReasonableFireStart). From WSUTComp (Calypto), GPLv3.
function AddVelocity(vector NewVelocity)
{
    if (!bIgnoreForces && NewVelocity != vect(0,0,0))
    {
        if (Level.TimeSeconds - NewNetPushLast > PUSH_BURST_GAP)
        {
            NewNetPushStart = Level.TimeSeconds;
            NewNetPushSpeed = 0;
        }
        NewNetPushSpeed += VSize(NewVelocity);
        NewNetPushLast = Level.TimeSeconds;
    }
    Super.AddVelocity(NewVelocity);
}

// The 3369 xPawn version with a None check on Weapon, which is None after the Super call
// when switching to no weapon (Accessed None 'Weapon' in the server log). The 3374 patch's
// xPawn has the same check. Skips xPawn's version: super(UnrealPawn) is what its Super
// calls. From WSUTComp, GPLv3.
function ServerChangedWeapon(Weapon OldWeapon, Weapon NewWeapon)
{
    local float InvisTime;

    if ( bInvis )
    {
        if ( (OldWeapon != None) && (OldWeapon.OverlayMaterial == InvisMaterial) )
            InvisTime = OldWeapon.ClientOverlayCounter;
        else
            InvisTime = 20000;
    }
    if (HasUDamage() || bInvis)
        SetWeaponOverlay(None, 0.f, true);

    super(UnrealPawn).ServerChangedWeapon(OldWeapon, NewWeapon);

    if (bInvis)
        SetWeaponOverlay(InvisMaterial, InvisTime, true);
    else if (HasUDamage())
        SetWeaponOverlay(UDamageWeaponMaterial, UDamageTime - Level.TimeSeconds, false);

    if (Weapon != None)
    {
        if (bBerserk)
            Weapon.StartBerserk();
        else if ( Weapon.bBerserk )
            Weapon.StopBerserk();
    }
}

// Steep slope clearance (ported from WSUTComp V31, 961b0eb and 523d471). At high FPS a
// player sliding down a steep slope can end up inside it: stuck on BSP and meshes, or
// falling through terrain. Server setting SlopeClearance (0 = off).

simulated function Destroyed()
{
    if (SlopeHelper != None)
        SlopeHelper.Destroy();
    Super.Destroyed();
}

function PossessedBy(Controller C)
{
    Super.PossessedBy(C);
    // Bots navigate with NotifyHitWall, which bDirectHitWall bypasses
    bDirectHitWall = PlayerController(C) != None;
}

// Players only get HitWall with bDirectHitWall: Controller.MinHitWall is -1, so the
// engine returns before the event (the stock Pawn.HitWall is empty). Sliding on
// something too steep to walk on, queue ApplySlopeClearance for the end of this
// physics step.
event HitWall(vector HitNormal, actor Wall)
{
    local Actor A;
    local int i;

    if (Physics != PHYS_Falling || Wall == None || !Wall.bWorldGeometry)
        return;

    if (RepInfo == None)
        foreach DynamicActors(class'UTComp_ServerReplicationInfo', RepInfo)
            break;
    if (RepInfo == None || RepInfo.SlopeClearance <= 0)
        return;

    if (SlopeHelper == None)
    {
        SlopeHelper = Spawn(class'UTComp_SlopeClearance', self);
        if (SlopeHelper == None)
            return;
    }

    // Once per step: the engine pops one PendingTouch at the end of each physics step
    for (A = PendingTouch; A != None && A != SlopeHelper && i < 8; A = A.PendingTouch)
        i++;
    if (A == SlopeHelper)
        SlopeNormal += HitNormal;
    else if (PendingTouch == None)
    {
        SlopeNormal = HitNormal;
        SlopeHelper.PendingTouch = None;
        PendingTouch = SlopeHelper;
    }
    // Otherwise another actor (a teleporter, a jump pad) waits for the end of this
    // step. Going in front of it would hold it back for as long as the pawn keeps
    // hitting walls in the air, so this step goes without the clearance.
}

// MoveActor stops 2 uu short along the move, so a slide leaves a gap of about
// 2.5 * sin(approach angle). physFalling makes Velocity parallel to the slope after
// each hit and only a frame of gravity points the next move back in, so at high fps
// the gap shrinks to float rounding and the next trace starts inside: BSP and meshes
// then block every move, terrain lets the pawn fall through. Restoring a fixed gap
// leaves Velocity alone, so gravity brings the pawn back at an angle that doesn't
// depend on fps, like a spectator's MoveSmooth. Called by UTComp_SlopeClearance.
function ApplySlopeClearance()
{
    local vector N, Dir, Start, HitLocation, HitNormal, Extent;
    local float Gap;

    N = Normal(SlopeNormal);
    SlopeNormal = vect(0,0,0);
    if (Physics != PHYS_Falling || N == vect(0,0,0) || RepInfo == None)
        return;

    Extent.X = CollisionRadius;
    Extent.Y = CollisionRadius;
    Extent.Z = CollisionHeight;
    // Over a 5 uu trace BSP, meshes and terrain all pull their hit back exactly 0.5 uu,
    // so starting 2.5 uu out the gap is Dist - 2 (and -2 means the start is obstructed)
    Start = Location + 2.5 * N;
    if (Trace(HitLocation, HitNormal, Location - 2.5 * N, Start, false, Extent) == None)
        return;
    Gap = ((Start - HitLocation) Dot N) - 2.0;
    if (Gap <= -2.0 || Gap >= RepInfo.SlopeClearance)
        return;

    // Never push up: along the normal, every step spent moving into the slope lifted
    // the pawn, ratcheting it up the slope at high fps. Pushed sideways, moving back in
    // only undoes the push and falling back lands lower. A ditch has no sideways out.
    Dir = N;
    if (Dir.Z > 0)
    {
        Dir.Z = 0;
        Dir = Normal(Dir);
    }
    if ((Dir Dot N) >= 0.5)
        Move(((RepInfo.SlopeClearance - Gap) / (Dir Dot N)) * Dir);
}

defaultproperties
{
	// The owning client's pawn never gets PossessedBy, so players are the default
	bDirectHitWall=True
	ShieldColor=(G=65,R=105)
	LinkColor=(G=100)
	shockcolor=(B=80,R=80)
	lgcolor=(B=80,G=40,R=40)
	beffectscleared=True
	oldteam=255
	BrightSkinColors(0)=(A=255)
	BrightSkinColors(1)=(R=200,A=255)
	BrightSkinColors(2)=(B=200,G=64,R=50,A=255)
	BrightSkinColors(3)=(B=200,G=64,R=200,A=255)
	BrightSkinColors(4)=(A=255)
	BrightSkinColors(5)=(R=200,A=255)
	BrightSkinColors(6)=(B=200,G=64,R=50,A=255)
	BrightSkinColors(7)=(B=200,G=64,R=200,A=255)
	bAlwaysRelevant=True
}
