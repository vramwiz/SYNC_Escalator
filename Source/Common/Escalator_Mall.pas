unit Escalator_Mall;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 商業施設の吹き抜けと店舗。走路の高さに合わせて上下階の床を切り分ける。

interface

uses Escalator_Mesh, Escalator_Model, Escalator_Scene, Escalator_World;

procedure BuildMallWorld(const Settings: TWorldSettings; Model: TEscalatorModel;
  OpenLandings: Boolean; var World: TStationWorld);

// 原点は到着フロアの床面。進行方向を +Z として店舗を配置する。
procedure BuildMallBackdrop(var Mesh: TMeshBuilder; const Settings: TWorldSettings; HalfWidth: Single);

implementation

uses System.Math, Escalator_Settings, Escalator_Details, Escalator_Airport;

const
  LandingLift = 0.35;
  MallPassage = 515.0;
  AirportPassage = 595.0;
  AirportHalfWidth = 1100.0;
  AirportGallery = 514.0;
  RetailRun = 500.0;
  LaneGap = 24.0;
  LandingDepth = 30.0;
  MinStackClearance = 190.0;

procedure BuildMallWorld(const Settings: TWorldSettings; Model: TEscalatorModel;
  OpenLandings: Boolean; var World: TStationWorld);
var
  Half, LowerComb, UpperComb, LowY, HighY, RoofY, ShellLowerZ, ShellUpperZ: Single;
  LeftOpening, RightOpening, Divider, StairRight, StairLeft: Single;
  LowerLevelY, UpperLevelY, Rise, ContinueLeft, ContinueRight: Single;
  Opposite, Airport: Boolean;
  Parts: TPartStyles;

  procedure Deck(X0, X1, Z0, Z1, Y, Thickness: Single);
  var
    TileX, TileZ, Row, Col: Integer;
    A, B, C, D: Single;
    Base, Tile, Edge: Cardinal;
  begin
    if (X1 <= X0) or (Z1 <= Z0) then Exit;
    TileX := 72;
    TileZ := 84;
    if Airport then
    begin
      TileX := 112;
      TileZ := 118;
    end;
    Base := MixColor(Parts[spGround].Color,$EFEAE0,0.60);
    Edge := MixColor(Parts[spFoundation].Color,$F3ECE1,0.62);
    for Row := Floor(Z0/TileZ) to Ceil(Z1/TileZ)-1 do
    begin
      C := Max(Z0,Row*TileZ+0.5);
      D := Min(Z1,(Row+1)*TileZ-0.5);
      if C >= D then Continue;
      for Col := Floor(X0/TileX) to Ceil(X1/TileX)-1 do
      begin
        A := Max(X0,Col*TileX+0.5);
        B := Min(X1,(Col+1)*TileX-0.5);
        if A >= B then Continue;
        Tile := MixColor(Base,$E7D7C2,0.07*((Row*3+Col+200) mod 5));
        TopFace(World.Mesh,Tile,A,B,C,D,Y-0.10);
      end;
    end;
    TopFace(World.Mesh,MixColor(Base,$777578,0.23),X0,X1,Z0,Z1,Y);
    if Parts[spFoundation].Enabled then
      MeshBeam(World.Mesh,Edge,X0,X1,Z0,Z1,Y+0.25,Y+0.25,Thickness);
  end;

  procedure Floors;
  begin
    Deck(World.LeftX,-Half,World.LowerZ,World.UpperZ,LowY,12);
    Deck(-Half,Half,World.LowerZ,LowerComb-PlatformLength,LowY,12);
    Deck(-Half,Half,Model.LowerGrade+StepPitch,World.UpperZ,LowY,12);
    if Opposite then
    begin
      Deck(Half,World.OppositeX-Half,World.LowerZ,World.UpperZ,LowY,12);
      if World.ContinuationX <> World.OppositeX then
      begin
        Deck(World.OppositeX-Half,World.OppositeX+Half,World.LowerZ,Model.UpperGrade-StepPitch,LowY,12);
        Deck(World.OppositeX-Half,World.OppositeX+Half,UpperComb+PlatformLength,World.UpperZ,LowY,12);
        Deck(World.OppositeX+Half,ContinueLeft,World.LowerZ,World.UpperZ,LowY,12);
      end;
      // 下へ向かう走路の上に床をかぶせず、降車側のフロアは足元から全幅に開く。
      Deck(ContinueLeft,ContinueRight,World.LowerZ,LowerComb-PlatformLength,LowY,12);
      Deck(ContinueLeft,ContinueRight,UpperComb+PlatformLength,World.UpperZ,LowY,12);
      Deck(ContinueRight,World.RightX,World.LowerZ,World.UpperZ,LowY,12);
    end else
      Deck(Half,World.RightX,World.LowerZ,World.UpperZ,LowY,12);

    Deck(World.LeftX,LeftOpening,World.LowerZ,World.UpperZ,HighY,LandingDepth);
    Deck(RightOpening,World.RightX,World.LowerZ,World.UpperZ,HighY,LandingDepth);
    Deck(LeftOpening,RightOpening,UpperComb+PlatformLength,World.UpperZ,HighY,LandingDepth);
    Deck(LeftOpening,-Half,UpperComb,UpperComb+PlatformLength,HighY,LandingDepth);
    if Opposite then
    begin
      Deck(Half,ContinueLeft,UpperComb,UpperComb+PlatformLength,HighY,LandingDepth);
      Deck(ContinueRight,RightOpening,UpperComb,UpperComb+PlatformLength,HighY,LandingDepth);
      Deck(Divider,RightOpening,World.LowerZ,LowerComb-PlatformLength,HighY,LandingDepth);
      Deck(Divider,World.OppositeX-Half,LowerComb-PlatformLength,LowerComb,HighY,LandingDepth);
      Deck(World.OppositeX+Half,RightOpening,LowerComb-PlatformLength,LowerComb,HighY,LandingDepth);
    end else
    begin
      Deck(Half,RightOpening,UpperComb,UpperComb+PlatformLength,HighY,LandingDepth);
      Deck(Divider,RightOpening,World.LowerZ,LowerComb,HighY,LandingDepth);
    end;
  end;

  procedure OuterLevels;
  begin
    // 視点の通らない隣の階にも床を設け、増設した走路の先を回廊につなぐ。
    Deck(World.LeftX,ContinueLeft,World.LowerZ,World.UpperZ,LowerLevelY,12);
    Deck(ContinueRight,World.RightX,World.LowerZ,World.UpperZ,LowerLevelY,12);
    Deck(ContinueLeft,ContinueRight,World.LowerZ,Model.UpperGrade-StepPitch,LowerLevelY,12);
    Deck(ContinueLeft,ContinueRight,UpperComb+PlatformLength,World.UpperZ,LowerLevelY,12);

    Deck(ContinueRight,World.RightX,World.LowerZ,World.UpperZ,UpperLevelY,LandingDepth);
    Deck(ContinueLeft-26,ContinueRight,World.LowerZ,LowerComb-PlatformLength,UpperLevelY,LandingDepth);
    Deck(ContinueLeft-26,ContinueLeft,LowerComb-PlatformLength,LowerComb,UpperLevelY,LandingDepth);
  end;

  procedure AirportFloors;
  begin
    // 1F は利用する走路の乗降板と踏面を避け、隣の列まで同じ床面を通す。
    Deck(World.LeftX,-Half,ShellLowerZ,ShellUpperZ,LowY,16);
    Deck(-Half,Half,ShellLowerZ,LowerComb-PlatformLength,LowY,16);
    Deck(-Half,Half,Model.LowerGrade+StepPitch,ShellUpperZ,LowY,16);
    Deck(Half,World.RightX,ShellLowerZ,ShellUpperZ,LowY,16);

    // 回廊を外側に離して、1F ロビーと吹き抜けを見渡せるようにする。
    Deck(-AirportGallery,LeftOpening,LowerComb-100,World.UpperZ,HighY,LandingDepth);
    Deck(RightOpening,AirportGallery,LowerComb-100,World.UpperZ,HighY,LandingDepth);
    Deck(LeftOpening,RightOpening,UpperComb+PlatformLength,World.UpperZ,HighY,LandingDepth);
    Deck(World.LeftX,-AirportGallery,UpperComb+PlatformLength,World.UpperZ,HighY,LandingDepth);
    Deck(AirportGallery,World.RightX,UpperComb+PlatformLength,World.UpperZ,HighY,LandingDepth);
    Deck(LeftOpening,-Half,UpperComb,UpperComb+PlatformLength,HighY,LandingDepth);
    if Opposite then
    begin
      Deck(Half,ContinueLeft,UpperComb,UpperComb+PlatformLength,HighY,LandingDepth);
      Deck(ContinueRight,RightOpening,UpperComb,UpperComb+PlatformLength,HighY,LandingDepth);
      // 2F から逆勾配で上がる走路を 3F の回廊に接続する。
      Deck(ContinueRight,AirportGallery,World.LowerZ,UpperComb,UpperLevelY,LandingDepth);
      Deck(ContinueLeft-25,ContinueRight,World.LowerZ,LowerComb-PlatformLength,UpperLevelY,LandingDepth);
      Deck(ContinueLeft-25,ContinueLeft,LowerComb-PlatformLength,LowerComb,UpperLevelY,LandingDepth);
    end else
      Deck(Half,RightOpening,UpperComb,UpperComb+PlatformLength,HighY,LandingDepth);
  end;

  procedure Guard(X, Z0, Z1, Y0, Y1: Single);
  var
    I, Count: Integer;
    Z, Y, A, B: Single;
    Metal, Inset: Cardinal;
  begin
    Count := Max(1,Ceil((Z1-Z0)/58));
    Metal := MixColor(Parts[spRail].Color,$8B8580,0.55);
    Inset := MixColor(Metal,$A8C5C8,0.68);
    MeshBeam(World.Mesh,Metal,X-2.6,X+2.6,Z0,Z1,Y0-98,Y1-98,4.4);
    MeshBeam(World.Mesh,Inset,X-0.9,X+0.9,Z0,Z1,Y0-24,Y1-24,4.0);
    for I := 0 to Count do
    begin
      Z := Z0+(Z1-Z0)*I/Count;
      Y := Y0+(Y1-Y0)*I/Count;
      A := Max(Z0,Z-1.55);
      B := Min(Z1,Z+1.55);
      MeshBeam(World.Mesh,Metal,X-1.55,X+1.55,A,B,Y-94,Y-94,94);
    end;
  end;

  procedure UseStairs;
  var
    I, Count: Integer;
    Z0, Z1, Y, Previous: Single;
    Base, Riser, Edge: Cardinal;
  begin
    Count := Max(1,Ceil((LowY-HighY)/17));
    Base := MixColor(Parts[spStairs].Color,$DED6CC,0.62);
    Riser := MixColor(Base,$665D58,0.23);
    Edge := MixColor(Base,$F7F1E3,0.65);
    Previous := LowY;
    for I := 0 to Count-1 do
    begin
      Z0 := Model.LowerGrade+(Model.UpperGrade-Model.LowerGrade)*I/Count;
      Z1 := Model.LowerGrade+(Model.UpperGrade-Model.LowerGrade)*(I+1)/Count;
      Y := LowY+(HighY-LowY)*(I+1)/Count;
      World.Mesh.Face(Riser,Vec(StairLeft,Y,Z0),Vec(StairLeft,Previous,Z0),
        Vec(StairRight,Previous,Z0),Vec(StairRight,Y,Z0));
      TopFace(World.Mesh,Edge,StairLeft,StairRight,Z0,Z0+2.5,Y);
      TopFace(World.Mesh,Base,StairLeft,StairRight,Z0+2.5,Z1,Y);
      Previous := Y;
    end;
    TopFace(World.Mesh,Base,StairLeft,StairRight,Model.UpperGrade,UpperComb,HighY);
    TopFace(World.Mesh,Base,StairLeft,StairRight,LowerComb,Model.LowerGrade,LowY-0.2);
    if Parts[spRail].Enabled then
    begin
      Guard(StairLeft+5,Model.LowerGrade,Model.UpperGrade,LowY,HighY);
      Guard(StairRight-5,Model.LowerGrade,Model.UpperGrade,LowY,HighY);
    end;
  end;

  procedure Wall(Side: Integer);
  var
    I, Count: Integer;
    Skin, Trim: Cardinal;
    X, Z0, Z1, A, B: Single;

    procedure Face(Color: Cardinal; StartZ, FinishZ, UpperY, LowerY, Inset: Single);
    var
      Plane: Single;
    begin
      Plane := X-Side*Inset;
      if Side < 0 then
        World.Mesh.Face(Color,Vec(Plane,LowerY,StartZ),Vec(Plane,LowerY,FinishZ),
          Vec(Plane,UpperY,FinishZ),Vec(Plane,UpperY,StartZ))
      else
        World.Mesh.Face(Color,Vec(Plane,LowerY,FinishZ),Vec(Plane,LowerY,StartZ),
          Vec(Plane,UpperY,StartZ),Vec(Plane,UpperY,FinishZ));
    end;

  begin
    X := World.LeftX;
    if Side > 0 then X := World.RightX;
    Skin := MixColor(Parts[spSideWall].Color,$F0E6D7,0.54);
    Trim := MixColor(Parts[spScenery].Color,$B8A692,0.65);
    Count := Ceil((ShellUpperZ-ShellLowerZ)/125);
    for I := 0 to Count-1 do
    begin
      Z0 := ShellLowerZ+(ShellUpperZ-ShellLowerZ)*I/Count;
      Z1 := ShellLowerZ+(ShellUpperZ-ShellLowerZ)*(I+1)/Count;
      A := Z0+0.55;
      B := Z1-0.55;
      Face(MixColor(Skin,$F4EBDF,0.05*(I mod 5)),A,B,HighY+1,LowerLevelY+2,0.08);
      Face(MixColor(Skin,$F5F4EF,0.07*(I mod 4)),A,B,RoofY,HighY-2,0.08);
      if Parts[spScenery].Enabled then
      begin
        Face(Trim,Z0,Z1,HighY+1,HighY+19,0.4);
        Face(Trim,Z0,Z1,LowY-12,LowY,0.4);
      end;
    end;
    Face(MixColor(Skin,$7D756F,0.32),ShellLowerZ,ShellUpperZ,RoofY,LowerLevelY+2,0);
  end;

  procedure Roof;
  var
    LeftWindow, RightWindow, Z, Spacing: Single;
    I, Fixtures: Integer;
    Frame, White, Sky: Cardinal;
  begin
    LeftWindow := LeftOpening+20;
    RightWindow := RightOpening-20;
    if Airport then
    begin
      LeftWindow := -562;
      RightWindow := 562;
    end;
    Frame := MixColor(Parts[spCeiling].Color,$ECE8DF,0.57);
    if Parts[spCeiling].Enabled then
    begin
      MeshBeam(World.Mesh,Frame,World.LeftX,LeftWindow,ShellLowerZ,ShellUpperZ,RoofY,RoofY,4);
      MeshBeam(World.Mesh,Frame,RightWindow,World.RightX,ShellLowerZ,ShellUpperZ,RoofY,RoofY,4);
      Sky := MixColor(Frame,$E3F4FC,0.79);
      World.Mesh.Face(Sky,Vec(LeftWindow,RoofY,ShellLowerZ),Vec(LeftWindow,RoofY,ShellUpperZ),
        Vec(RightWindow,RoofY,ShellUpperZ),Vec(RightWindow,RoofY,ShellLowerZ),1,True);
      Spacing := (ShellUpperZ-ShellLowerZ)/Ceil((ShellUpperZ-ShellLowerZ)/144);
      Z := ShellLowerZ+Spacing*0.5;
      while Z < ShellUpperZ do
      begin
        MeshBeam(World.Mesh,Frame,LeftWindow,RightWindow,Z-3,Z+3,RoofY,RoofY,4);
        Z := Z+Spacing;
      end;
      MeshBeam(World.Mesh,Frame,(LeftWindow+RightWindow)*0.5-3,(LeftWindow+RightWindow)*0.5+3,
        ShellLowerZ,ShellUpperZ,RoofY,RoofY,5);
    end;
    if not Parts[spLight].Enabled then Exit;
    Fixtures := Min(Settings.Lights,36);
    White := MixColor(Parts[spLight].Color,$FFFFFF,0.35);
    for I := 0 to Fixtures-1 do
    begin
      Z := ShellLowerZ+(ShellUpperZ-ShellLowerZ)*(I+0.44+(Settings.Seed mod 13)*0.01)/Fixtures;
      World.Mesh.Face(White,Vec(World.LeftX+38,RoofY+4.5,Z-8),Vec(World.LeftX+38,RoofY+4.5,Z+8),
        Vec(LeftWindow-13,RoofY+4.5,Z+8),Vec(LeftWindow-13,RoofY+4.5,Z-8),1,True);
      World.Mesh.Face(White,Vec(RightWindow+13,RoofY+4.5,Z-8),Vec(RightWindow+13,RoofY+4.5,Z+8),
        Vec(World.RightX-38,RoofY+4.5,Z+8),Vec(World.RightX-38,RoofY+4.5,Z-8),1,True);
    end;
  end;

begin
  World.Mesh.Clear;
  Parts := Settings.Parts;
  Half := Model.HalfBodyWidth;
  Opposite := Parts[spOpposite].Enabled;
  Airport := Settings.Kind = skAirport;
  World.HasOppositeFlight := Opposite and not Airport;
  World.HasLowerContinuation := World.HasOppositeFlight;
  World.OppositeX := 2*Half+LaneGap;
  // 隣の走路を水平に180度回す。側面視では交差し、実際の X 座標は離れている。
  World.OppositeForwardSign := -1;
  World.OpenLandings := OpenLandings;
  World.LeftX := -Half-261;
  World.CeilingHeight := 353;
  LowerComb := Model.LowerComb;
  UpperComb := Model.UpperComb;
  World.LowerZ := LowerComb-MallPassage;
  World.UpperZ := UpperComb+MallPassage;
  if Airport then
  begin
    World.LowerZ := LowerComb-AirportPassage;
    World.UpperZ := UpperComb+AirportPassage;
  end;
  ShellLowerZ := World.LowerZ;
  ShellUpperZ := World.UpperZ;
  if OpenLandings then
  begin
    ShellLowerZ := ShellLowerZ-RetailRun;
    ShellUpperZ := ShellUpperZ+RetailRun;
  end;
  LowY := Model.DeckY(LowerComb)-LandingLift;
  HighY := Model.DeckY(UpperComb)-LandingLift;
  Rise := 0;
  World.ContinuationX := World.OppositeX;
  if Opposite then
  begin
    Rise := LowY-HighY;
    // 段数が少ない場合は上下の筐体・欄干が重ならないよう、増設走路を一列外へ出す。
    if World.HasOppositeFlight and (Rise < MinStackClearance) then World.ContinuationX := World.ContinuationX+2*Half+LaneGap;
  end;
  World.ContinuationRise := Rise;
  ContinueLeft := World.ContinuationX-Half;
  ContinueRight := World.ContinuationX+Half;
  World.RightX := ContinueRight+226;
  if Airport then
  begin
    World.LeftX := -AirportHalfWidth;
    World.RightX := AirportHalfWidth;
  end;
  World.LandingLeftX := World.LeftX;
  World.LandingRightX := World.RightX;
  LowerLevelY := LowY+Rise;
  UpperLevelY := HighY-Rise;
  RoofY := UpperLevelY-World.CeilingHeight;
  StairRight := -Half-27;
  StairLeft := StairRight-100;
  LeftOpening := -Half-17;
  if Parts[spStairs].Enabled then LeftOpening := StairLeft-9;
  RightOpening := ContinueRight+17;
  Divider := World.OppositeX*0.5;

  if Airport then
  begin
    LeftOpening := -233;
    RightOpening := ContinueRight+52;
    if Parts[spGround].Enabled then AirportFloors;
    if Parts[spRail].Enabled then
    begin
      Guard(LeftOpening,LowerComb-100,UpperComb,HighY,HighY);
      Guard(RightOpening,LowerComb-100,UpperComb,HighY,HighY);
      if Opposite then Guard(ContinueRight,LowerComb,UpperComb,UpperLevelY,UpperLevelY);
    end;
    AddAirportLobby(World.Mesh,Settings,LowY,RoofY,LowerComb,UpperComb);
    Roof;
    Exit;
  end;

  if Parts[spGround].Enabled then
  begin
    Floors;
    if Opposite then OuterLevels;
  end;
  if Parts[spStairs].Enabled then UseStairs;
  if Parts[spRail].Enabled then
  begin
    Guard(LeftOpening,LowerComb,UpperComb,HighY,HighY);
    Guard(RightOpening,LowerComb,UpperComb,HighY,HighY);
  end;
  if Parts[spSideWall].Enabled then
  begin
    Wall(-1);
    Wall(1);
  end;
  Roof;
end;

procedure BuildMallBackdrop(var Mesh: TMeshBuilder; const Settings: TWorldSettings; HalfWidth: Single);
var
  Offset, X0, X1, Z0: Single;
  Letters: TFloorText;
  Row, Col, Columns: Integer;
  Tint, Soffit, Diffuser: Cardinal;

  function Color(Base: Cardinal): Cardinal;
  begin
    Result := TintColor(Base,Tint);
  end;

  procedure Box(Base: Cardinal; X0, X1, Top, Bottom, Z0, Z1: Single);
  begin
    MeshBeam(Mesh,Color(Base),X0,X1,Z0,Z1,Top,Top,Bottom-Top);
  end;

  procedure Shop(Center, Z: Single; const Name: string; SignColor, Interior: Cardinal);
  var
    X: Single;
    Bay: Integer;
  begin
    Box($D5C9B9,Center-112,Center+112,-263,0,Z+63,Z+82);
    Box($766864,Center-110,Center+110,-221,-183,Z,Z+63);
    Mesh.Face(Color(SignColor),Vec(Center-103,-187,Z-0.1),Vec(Center+103,-187,Z-0.1),
      Vec(Center+103,-216,Z-0.1),Vec(Center-103,-216,Z-0.1),1,True);
    Letters.AddToSign(Mesh,Name,Color($FFFFFF),Center,-201,Z-0.3,158,17);
    Box(Interior,Center-109,Center+109,-183,-29,Z+46,Z+64);
    for Bay := -2 to 2 do
    begin
      X := Center+Bay*42;
      Box($6E6E6C,X-1.7,X+1.7,-184,-23,Z+1,Z+6);
      Box($DECDB9,X-15,X+15,-74,-66,Z+26,Z+45);
      Box(MixColor(Interior,$637F82,0.40),X-11,X+11,-107,-74,Z+31,Z+42);
      Box($F1E5CB,X-13,X+13,-149,-145,Z+26,Z+45);
    end;
    Box($D0BFB2,Center-110,Center+110,-28,0,Z,Z+63);
  end;

begin
  Mesh.Clear;
  Tint := Settings.Parts[spDistant].Color;
  Offset := Min(202,HalfWidth-117);
  if Settings.Parts[spGround].Enabled then
  begin
    Columns := Ceil(2*HalfWidth/72);
    for Row := 0 to 6 do
      for Col := 0 to Columns-1 do
      begin
        Z0 := Row*72+0.45;
        X0 := -HalfWidth+2*HalfWidth*Col/Columns+0.45;
        X1 := -HalfWidth+2*HalfWidth*(Col+1)/Columns-0.45;
        TopFace(Mesh,Color(MixColor(Settings.Parts[spGround].Color,$F3EADB,
          0.53+0.06*((Row+Col) mod 4))),X0,X1,Z0,Min(RetailRun,Z0+71),-0.12);
      end;
    TopFace(Mesh,Color(MixColor(Settings.Parts[spGround].Color,$D0C5B6,0.58)),
      -HalfWidth,HalfWidth,0,RetailRun,0);
  end;
  // 高い吹き抜けから店舗側に入る箇所だけに、低い天井と照明を設ける。
  if Settings.Parts[spCeiling].Enabled then
  begin
    Soffit := MixColor(Settings.Parts[spCeiling].Color,$F0E9DF,0.56);
    Box(Soffit,-HalfWidth,HalfWidth,-318,-312,0,RetailRun);
    if Settings.Parts[spLight].Enabled then
    begin
      Diffuser := Color(MixColor(Settings.Parts[spLight].Color,$FFFFFF,0.31));
      for Row := 0 to Min(4,Settings.Lights)-1 do
      begin
        Z0 := 48+Row*105;
        Mesh.Face(Diffuser,Vec(-86,-311,Z0),Vec(-86,-311,Z0+20),
          Vec(86,-311,Z0+20),Vec(86,-311,Z0),1,True);
      end;
    end;
  end;
  if Settings.Parts[spScenery].Enabled then
  begin
    Shop(-Offset,174,'ファッション',$507678,$C0CECC);
    Shop(Offset,228,'カフェ',$AB7959,$E6BF93);
    // 案内板は化粧梁に取り付け、中央に奥へ続く通路を通す。
    Box($D1C3B2,-HalfWidth,HalfWidth,-309,-282,120,145);
    Box($B8A894,-HalfWidth,-HalfWidth+15,-282,0,120,145);
    Box($B8A894,HalfWidth-15,HalfWidth,-282,0,120,145);
    Box($8D7D6F,-79,79,-286,-250,117,133);
    Letters.AddToSign(Mesh,'ショッピングフロア',Color($FFFFFF),0,-267,116.8,137,15);
    if Settings.Parts[spSideWall].Enabled then
    begin
      Box($C9BEAF,-HalfWidth,-91,-278,0,342,363);
      Box($C9BEAF,91,HalfWidth,-278,0,342,363);
      Box($B7A696,-96,-91,-250,0,350,RetailRun);
      Box($B7A696,91,96,-250,0,350,RetailRun);
    end;
    Box($94816E,-198,-126,-46,-34,91,119);
    Box($898A83,-190,-183,-34,0,97,113);
    Box($898A83,-142,-135,-34,0,97,113);
  end;
end;

end.
