unit Escalator_Model;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 床・筐体・手すりの固定メッシュと、移動する踏段・ベルトの印を生成する。

interface

uses
  Escalator_Mesh, Escalator_Settings, Escalator_Details;

const
  MinSteps = 5;
  DefaultSteps = 20;
  MaxSteps = 50;
  StepPitch = 28.0;       // Z 方向の踏段間隔
  TreadPhaseOffset = 0.33*StepPitch;
  WalkwayPitch = 62.0;
  PlatformLength = 72.0;
  MinIncline = 30;
  DefaultIncline = 35;
  MaxIncline = 35;

type
  TRailPoint = record
    Position, Normal: TVec3;
    Distance: Double;
  end;

  TEscalatorModel = class
  private
    FLowerGrade, FUpperGrade, FHalfRise: Single;
    FLowerComb, FUpperComb, FSkirtTopOffset: Single;
    FRisePerRun, FBeltTravelScale: Double;
    FRail: TArray<TRailPoint>;
    FRailCount: Integer;
    FReturnStart, FReturnEnd: Double;
    FFixedMesh: TMeshBuilder;
    FGlassMesh: array[Boolean] of TMeshBuilder;
    FLabels: array[TLanding, Boolean] of TMeshBuilder;
    FSignals: array[TTravelDirection] of TMeshBuilder;
    FFloorText: array[TLanding] of TFloorText;
    FFloorLengths: array[TLanding] of Single;
    FHalfStepWidth, FHalfBodyWidth, FRailX: Single;
    FGrooves: Integer;
    FPanel: TPanelKind;
    FFlat: Boolean;
    FPitch: Single;
    FShowBoundary, FShowSignal, FShowGround, FShowFoundation, FShowRail: Boolean;
    FSignalTint: Cardinal;
    FColors: TEscalatorPalette;
    FShellInside, FShellTop, FShellDark, FGlassColor, FUnderside: Cardinal;
    FFloorEdge, FFloorSeam, FCombSteel, FGrooveWall, FGrooveBottom, FRiser, FBeltMark: Cardinal;
    function GetGlassMesh(Left: Boolean): TMeshBuilder;
    function SignalMesh(Direction: TTravelDirection): TMeshBuilder;
    function LabelMesh(Landing: TLanding; Direction: TTravelDirection): TMeshBuilder;
    function DeckSlope(Z: Single): Single;
    procedure BuildLandings(const Labels: TFloorLabels);
    procedure BuildHousing;
    procedure BuildRail;
    function RailPointAt(Distance: Double): TRailPoint;
    procedure BuildSteps(Phase: Double; var Mesh: TMeshBuilder);
    procedure BuildBeltMarks(Travel: Double; var Mesh: TMeshBuilder);
  public
    // 形状・外観設定を反映する。部品の頂点バッファは次の Build までモデルが保持する。
    procedure Build(const Settings: TEscalatorSettings);
    // DeckY はモデル長手方向 Z に対応する床または走路の高さ。Y は下向きが正。
    function DeckY(Z: Single): Single;
    // BuildMoving の原点から下側の乗り口に踏板の中心を合わせるための位相差。
    function PhaseOffset: Double;
    property Pitch: Single read FPitch;
    property LowerComb: Single read FLowerComb;
    property UpperComb: Single read FUpperComb;
    property LowerGrade: Single read FLowerGrade;
    property UpperGrade: Single read FUpperGrade;
    property HalfBodyWidth: Single read FHalfBodyWidth;
    property RailX: Single read FRailX;
    // Travel はオブジェクト先頭からの符号付き Z 移動量。Mesh の描画頂点を置き換える。
    procedure BuildMoving(Travel: Double; var Mesh: TMeshBuilder);
    property FixedMesh: TMeshBuilder read FFixedMesh;
    property GlassMesh[Left: Boolean]: TMeshBuilder read GetGlassMesh;
    property FloorLabels[Landing: TLanding; Direction: TTravelDirection]: TMeshBuilder read LabelMesh;
    property Signals[Direction: TTravelDirection]: TMeshBuilder read SignalMesh;
  end;

implementation

uses
  System.Math;

const
  Transition = 2*StepPitch;
  Approach = 2.5*StepPitch;
  GlassOpacity = 0.28;
  RailOverhang = 14.0;
  RailHeight = 82.0; // 踏段の走路から握りベルトの中心までの高さ
  RailReturnHeight = 12.0;
  RailNoseRun = 19.0;
  RailNoseRise = 0.5*(RailHeight-RailReturnHeight);
  RailHalfWidth = 5.5;
  RailThickness = 2.5;
  PanelInset = 1.7;
  RailSides = 8;
  RailNoseSegments = 24;
  NoSurface = $FFFFFFFF;

// 乗降口の楕円と外向き法線。ベルトと欄干の縁で同じ折り返し曲線を使う。
function RailTurn(Z, TopY, Direction, Angle: Single; out Normal: TVec3): TVec3;
var
  S, C: Single;
begin
  SinCos(Angle,S,C);
  Result := Vec(0,TopY+RailNoseRise*(1-C),Z+Direction*RailNoseRun*S);
  Normal := Vec(0,-C/RailNoseRise,Direction*S/RailNoseRun);
  Normal := Scale(Normal,1/Sqrt(Dot(Normal,Normal)));
end;

function Wrap(Value, Period: Double): Double;
begin
  Result := Value-Floor(Value/Period)*Period;
end;

function GradeIntegral(T: Single): Single;
begin
  // 勾配を 0 から一定値まで滑らかに変え、床側と斜面側を連続につなぐ。
  Result := T*T*T*(1-0.5*T);
end;

function TEscalatorModel.DeckY(Z: Single): Single;
var
  FromStart, FromEnd: Single;
begin
  if FFlat then Exit(0);
  FromStart := Z-FLowerGrade;
  FromEnd := FUpperGrade-Z;
  if FromStart <= 0 then Exit(FHalfRise);
  if FromEnd <= 0 then Exit(-FHalfRise);
  if FromStart < Transition then
    Exit(FHalfRise-FRisePerRun*Transition*GradeIntegral(FromStart/Transition));
  if FromEnd < Transition then
    Exit(-FHalfRise+FRisePerRun*Transition*GradeIntegral(FromEnd/Transition));
  Result := -Z*FRisePerRun;
end;

function TEscalatorModel.DeckSlope(Z: Single): Single;
var
  T: Single;
begin
  T := EnsureRange(Min(Z-FLowerGrade,FUpperGrade-Z)/Transition,0.0,1.0);
  Result := -FRisePerRun*T*T*(3-2*T);
end;

procedure Top(var Mesh: TMeshBuilder; Color: Cardinal; X0, X1, Y, Z0, Z1: Single);
begin
  Mesh.Face(Color,Vec(X0,Y,Z0),Vec(X1,Y,Z0),Vec(X1,Y,Z1),Vec(X0,Y,Z1));
end;

procedure EndFace(var Mesh: TMeshBuilder; Color: Cardinal;
  X0, X1, Y0, Y1, Z: Single; FarEnd: Boolean);
begin
  if FarEnd then
    Mesh.Face(Color,Vec(X0,Y0,Z),Vec(X1,Y0,Z),Vec(X1,Y1,Z),Vec(X0,Y1,Z))
  else
    Mesh.Face(Color,Vec(X0,Y0,Z),Vec(X0,Y1,Z),Vec(X1,Y1,Z),Vec(X1,Y0,Z));
end;

procedure Span(var Mesh: TMeshBuilder; X0, X1, Y0, Y1, Z0, Z1, Height: Single;
  TopColor, LeftColor, RightColor, BottomColor: Cardinal);
begin
  if TopColor <> NoSurface then
    Mesh.Face(TopColor,Vec(X0,Y0,Z0),Vec(X1,Y0,Z0),Vec(X1,Y1,Z1),Vec(X0,Y1,Z1));
  Mesh.Face(LeftColor,Vec(X0,Y1,Z1),Vec(X0,Y1+Height,Z1),
    Vec(X0,Y0+Height,Z0),Vec(X0,Y0,Z0));
  Mesh.Face(RightColor,Vec(X1,Y0,Z0),Vec(X1,Y0+Height,Z0),
    Vec(X1,Y1+Height,Z1),Vec(X1,Y1,Z1));
  if BottomColor <> NoSurface then
    Mesh.Face(BottomColor,Vec(X0,Y0+Height,Z0),Vec(X0,Y1+Height,Z1),
      Vec(X1,Y1+Height,Z1),Vec(X1,Y0+Height,Z0));
end;

procedure TEscalatorModel.BuildLandings(const Labels: TFloorLabels);
  procedure Landing(End_: TLanding; CombZ, Direction: Single);
  var
    Len, Y, EndZ, LabelDepth, Center, LabelStart, LabelEnd, LabelHalfWidth: Single;
    PanelColor: Cardinal;
    TowardsUpper: Boolean;

    procedure Plate(FromZ, ToZ: Single; Color: Cardinal);
    var
      A, B: Single;
    begin
      A := CombZ+Direction*FromZ;
      B := CombZ+Direction*ToZ;
      Span(FFixedMesh,-FHalfBodyWidth,FHalfBodyWidth,Y,Y,Min(A,B),Max(A,B),
        25,Color,FFloorEdge,FFloorEdge,FUnderside);
    end;

    procedure FloorRun(FromZ, ToZ: Single; Color: Cardinal);
    var
      I, Segments: Integer;
    begin
      Segments := Ceil((ToZ-FromZ)/8);
      for I := 0 to Segments-1 do
        Plate(FromZ+(ToZ-FromZ)*I/Segments,FromZ+(ToZ-FromZ)*(I+1)/Segments,Color);
    end;

  begin
    Len := FFloorLengths[End_];
    Y := DeckY(CombZ)-0.35;
    Plate(0,4,FCombSteel);
    PanelColor := FCombSteel;
    if FShowBoundary then PanelColor := FColors[ecBoundary];
    Plate(4,5.5,PanelColor);
    Plate(5.5,8,FCombSteel);
    LabelDepth := Min(24,0.50*(Len-8));
    Center := 8+0.58*(Len-8);
    LabelHalfWidth := 0.80*FHalfStepWidth;
    if FShowGround then
    begin
      FloorRun(8,Center-0.5*LabelDepth,FColors[ecFloor]);
      FloorRun(Center-0.5*LabelDepth,Center+0.5*LabelDepth,NoSurface);
      FloorRun(Center+0.5*LabelDepth,Len,FColors[ecFloor]);
      LabelStart := CombZ+Direction*(Center-0.5*LabelDepth);
      LabelEnd := CombZ+Direction*(Center+0.5*LabelDepth);
      Top(FFixedMesh,FColors[ecFloor],-FHalfBodyWidth,-LabelHalfWidth,
        Y,Min(LabelStart,LabelEnd),Max(LabelStart,LabelEnd));
      Top(FFixedMesh,FColors[ecFloor],LabelHalfWidth,FHalfBodyWidth,
        Y,Min(LabelStart,LabelEnd),Max(LabelStart,LabelEnd));
      EndZ := CombZ+Direction*Len;
      EndFace(FFixedMesh,FFloorEdge,-FHalfBodyWidth,FHalfBodyWidth,Y,Y+25,EndZ,Direction>0);
    end;
    EndFace(FFixedMesh,FFloorSeam,-FHalfStepWidth,FHalfStepWidth,Y,Y+2,CombZ,Direction<0);

    for TowardsUpper := False to True do
    begin
      FLabels[End_,TowardsUpper].Clear;
      FFloorText[End_].AddToMesh(FLabels[End_,TowardsUpper],Labels[End_],FColors[ecLabel],
        FColors[ecFloor],FShowGround,TowardsUpper,CombZ+Direction*Center,Y,2*LabelHalfWidth,LabelDepth);
    end;
    if FShowSignal then
      AddSignal(FFixedMesh,FSignals,End_,FRailX,CombZ,Y,FSignalTint,FFlat);
  end;
begin
  Landing(ldLower,FLowerComb,-1);
  Landing(ldUpper,FUpperComb,1);
end;

procedure TEscalatorModel.BuildHousing;
  procedure BuildPanel(Left: Boolean);
  var
    X0, X1, Z0, Z1, Y0, Y1, StartZ, EndZ, CenterX: Single;
    LeftColor, RightColor: Cardinal;
    A, B, C, D: TVec3;

    procedure PanelSection(FromZ, ToZ: Single; OnLanding: Boolean);
    var
      I, Segments: Integer;
    begin
      if FFlat then Segments := Ceil((ToZ-FromZ)/112)
      else Segments := Ceil((ToZ-FromZ)/12);
      for I := 0 to Segments-1 do
      begin
        Z0 := FromZ+(ToZ-FromZ)*I/Segments;
        Z1 := FromZ+(ToZ-FromZ)*(I+1)/Segments;
        Y0 := DeckY(Z0);
        Y1 := DeckY(Z1);
        Span(FFixedMesh,X0,X1,Y0-RailHeight+PanelInset,Y1-RailHeight+PanelInset,Z0,Z1,
          4-PanelInset,NoSurface,FShellTop,FShellTop,NoSurface);
        if FPanel = pkGlass then
        begin
          A := Vec(CenterX,Y0-RailHeight+4,Z0);
          B := Vec(CenterX,Y0-12,Z0);
          C := Vec(CenterX,Y1-12,Z1);
          D := Vec(CenterX,Y1-RailHeight+4,Z1);
          FGlassMesh[Left].Face(FGlassColor,A,B,C,D,GlassOpacity);
          FGlassMesh[Left].Face(FGlassColor,D,C,B,A,GlassOpacity);
        end else
          Span(FFixedMesh,X0,X1,Y0-RailHeight+4,Y1-RailHeight+4,Z0,Z1,
            RailHeight-16,NoSurface,LeftColor,RightColor,NoSurface);
        Span(FFixedMesh,X0,X1,Y0-12,Y1-12,Z0,Z1,
          12-FSkirtTopOffset,NoSurface,FShellDark,FShellDark,NoSurface);
        if OnLanding then
          Span(FFixedMesh,X0,X1,Y0-FSkirtTopOffset,Y1-FSkirtTopOffset,Z0,Z1,
            FSkirtTopOffset,NoSurface,FShellDark,FShellDark,NoSurface);
      end;
    end;

    procedure CloseNose(Z, Direction: Single);
    var
      K: Integer;
      Y, Angle: Single;
      Center, Previous, Next, Normal, A, B, LeftNormal, RightNormal: TVec3;
    begin
      Y := DeckY(Z)-RailHeight;
      Previous := Vec(0,Y+PanelInset,Z);
      Center := Vec(CenterX,Y+RailNoseRise,Z);
      LeftNormal := Vec(-1,0,0);
      RightNormal := Vec(1,0,0);
      for K := 1 to RailNoseSegments do
      begin
        Angle := K*Pi/RailNoseSegments;
        Next := RailTurn(Z,Y,Direction,Angle,Normal);
        Next := Add(Next,Scale(Normal,-PanelInset));
        A := Previous;
        B := Next;
        if Direction < 0 then
        begin
          A := Next;
          B := Previous;
        end;
        if FPanel = pkGlass then
        begin
          A.X := CenterX;
          B.X := CenterX;
          FGlassMesh[Left].Triangle(FGlassColor,Center,A,B,LeftNormal,LeftNormal,LeftNormal,GlassOpacity);
          FGlassMesh[Left].Triangle(FGlassColor,Center,B,A,RightNormal,RightNormal,RightNormal,GlassOpacity);
        end else
        begin
          A.X := X0;
          B.X := X0;
          Center.X := X0;
          FFixedMesh.Triangle(LeftColor,Center,A,B,LeftNormal,LeftNormal,LeftNormal);
          A.X := X1;
          B.X := X1;
          Center.X := X1;
          FFixedMesh.Triangle(RightColor,Center,B,A,RightNormal,RightNormal,RightNormal);
        end;
        FFixedMesh.Face(FShellDark,Vec(X0,A.Y,A.Z),Vec(X1,A.Y,A.Z),
          Vec(X1,B.Y,B.Z),Vec(X0,B.Y,B.Z));
        Previous := Next;
      end;
      EndFace(FFixedMesh,FShellDark,X0,X1,Y+2*RailNoseRise-PanelInset,Y+RailHeight,Z,Direction>0);
    end;

  begin
    CenterX := FRailX;
    LeftColor := FShellInside;
    RightColor := FColors[ecPanel];
    if Left then
    begin
      CenterX := -FRailX;
      LeftColor := FColors[ecPanel];
      RightColor := FShellInside;
    end;
    X0 := CenterX-3.3;
    X1 := CenterX+3.3;
    StartZ := FLowerComb-RailOverhang;
    EndZ := FUpperComb+RailOverhang;
    PanelSection(StartZ,FLowerComb,True);
    PanelSection(FLowerComb,FUpperComb,False);
    PanelSection(FUpperComb,EndZ,True);
    CloseNose(StartZ,-1);
    CloseNose(EndZ,1);
  end;

var
  I, Segments: Integer;
  Z0, Z1, Y0, Y1: Single;
begin
  if FShowFoundation then
  begin
    if FFlat then Segments := 1
    else Segments := Ceil((FUpperComb-FLowerComb)/12);
    for I := 0 to Segments-1 do
    begin
      Z0 := FLowerComb+(FUpperComb-FLowerComb)*I/Segments;
      Z1 := FLowerComb+(FUpperComb-FLowerComb)*(I+1)/Segments;
      Y0 := DeckY(Z0);
      Y1 := DeckY(Z1);
      Span(FFixedMesh,-FHalfBodyWidth,FHalfBodyWidth,Y0+12,Y1+12,Z0,Z1,
        13,NoSurface,FColors[ecBody],FColors[ecBody],FUnderside);
      Span(FFixedMesh,-FHalfBodyWidth,-FHalfStepWidth,Y0-FSkirtTopOffset,Y1-FSkirtTopOffset,Z0,Z1,
        12+FSkirtTopOffset,FShellTop,FColors[ecBody],FShellDark,FUnderside);
      Span(FFixedMesh,FHalfStepWidth,FHalfBodyWidth,Y0-FSkirtTopOffset,Y1-FSkirtTopOffset,Z0,Z1,
        12+FSkirtTopOffset,FShellTop,FShellDark,FColors[ecBody],FUnderside);
    end;
    for I := 0 to 1 do
    begin
      Z0 := FLowerComb;
      if I = 1 then Z0 := FUpperComb;
      Y0 := DeckY(Z0);
      EndFace(FFixedMesh,FColors[ecBody],-FHalfBodyWidth,-FHalfStepWidth,Y0-FSkirtTopOffset,Y0+0.15,Z0,I=1);
      EndFace(FFixedMesh,FColors[ecBody],FHalfStepWidth,FHalfBodyWidth,Y0-FSkirtTopOffset,Y0+0.15,Z0,I=1);
    end;
  end;
  if FShowRail then
  begin
    BuildPanel(True);
    BuildPanel(False);
  end;
end;

procedure TEscalatorModel.BuildRail;
var
  StartZ, EndZ, Z, Y, Slope, Angle, X: Single;
  I, J, K, Side, Segments, TopEnd, ReturnEnd: Integer;
  RingCos, RingSin: array[0..RailSides] of Single;
  A, B, C, D, NA, NB, NC, ND, Position, Normal: TVec3;

  procedure AddPoint(const Position, Normal: TVec3);
  var
    Delta: TVec3;
  begin
    FRail[FRailCount].Position := Position;
    FRail[FRailCount].Normal := Normal;
    FRail[FRailCount].Distance := 0;
    if FRailCount > 0 then
    begin
      Delta := Subtract(Position,FRail[FRailCount-1].Position);
      FRail[FRailCount].Distance := FRail[FRailCount-1].Distance+Sqrt(Dot(Delta,Delta));
    end;
    Inc(FRailCount);
  end;

  procedure RingVertex(Node, Sector: Integer; out Point, Normal: TVec3);
  var
    Radial: TVec3;
  begin
    Radial := FRail[Node].Normal;
    Point := Add(FRail[Node].Position,Scale(Radial,RingSin[Sector]*RailThickness));
    Point.X := X+RingCos[Sector]*RailHalfWidth;
    Normal := Scale(Radial,RingSin[Sector]/RailThickness);
    Normal.X := RingCos[Sector]/RailHalfWidth;
    Normal := Scale(Normal,1/Sqrt(Dot(Normal,Normal)));
  end;

begin
  StartZ := FLowerComb-RailOverhang;
  EndZ := FUpperComb+RailOverhang;
  if FFlat then Segments := 1
  else Segments := Ceil((EndZ-StartZ)/10);
  SetLength(FRail,2*Segments+2*RailNoseSegments+1);
  FRailCount := 0;
  for I := 0 to Segments do
  begin
    Z := StartZ+(EndZ-StartZ)*I/Segments;
    Slope := DeckSlope(Z);
    AddPoint(Vec(0,DeckY(Z)-RailHeight,Z),Scale(Vec(0,-1,Slope),1/Sqrt(1+Sqr(Slope))));
  end;
  Y := DeckY(EndZ)-RailHeight;
  for I := 1 to RailNoseSegments do
  begin
    Angle := I*Pi/RailNoseSegments;
    Position := RailTurn(EndZ,Y,1,Angle,Normal);
    AddPoint(Position,Normal);
  end;
  TopEnd := FRailCount-1;
  FReturnStart := FRail[TopEnd].Distance;
  for I := Segments-1 downto 0 do
  begin
    Z := StartZ+(EndZ-StartZ)*I/Segments;
    Slope := DeckSlope(Z);
    AddPoint(Vec(0,DeckY(Z)-RailReturnHeight,Z),
      Scale(Vec(0,1,-Slope),1/Sqrt(1+Sqr(Slope))));
  end;
  ReturnEnd := FRailCount-1;
  FReturnEnd := FRail[ReturnEnd].Distance;
  Y := DeckY(StartZ)-RailHeight;
  for I := 1 to RailNoseSegments do
  begin
    Angle := (RailNoseSegments-I)*Pi/RailNoseSegments;
    Position := RailTurn(StartZ,Y,-1,Angle,Normal);
    AddPoint(Position,Normal);
  end;

  for K := 0 to RailSides do
  begin
    Angle := 2*Pi*K/RailSides;
    RingCos[K] := Cos(Angle);
    RingSin[K] := Sin(Angle);
  end;
  for Side := -1 to 1 do
  begin
    if Side = 0 then Continue;
    X := Side*FRailX;
    for J := 0 to FRailCount-2 do
    begin
      // 下側の戻り区間は側板の内側に入る。
      if (J >= TopEnd) and (J < ReturnEnd) then Continue;
      for K := 0 to RailSides-1 do
      begin
        RingVertex(J,K,A,NA);
        RingVertex(J+1,K,B,NB);
        RingVertex(J+1,K+1,C,NC);
        RingVertex(J,K+1,D,ND);
        FFixedMesh.Triangle(FColors[ecBelt],A,B,C,NA,NB,NC);
        FFixedMesh.Triangle(FColors[ecBelt],A,C,D,NA,NC,ND);
      end;
    end;
  end;
end;

function TEscalatorModel.RailPointAt(Distance: Double): TRailPoint;
var
  First, Last, Mid: Integer;
  T: Single;
begin
  First := 0;
  Last := FRailCount-1;
  Result.Distance := Wrap(Distance,FRail[Last].Distance);
  while Last-First > 1 do
  begin
    Mid := (First+Last) div 2;
    if FRail[Mid].Distance <= Result.Distance then First := Mid
    else Last := Mid;
  end;
  T := (Result.Distance-FRail[First].Distance)/(FRail[Last].Distance-FRail[First].Distance);
  Result.Position := Add(FRail[First].Position,
    Scale(Subtract(FRail[Last].Position,FRail[First].Position),T));
  Result.Normal := Add(FRail[First].Normal,Scale(Subtract(FRail[Last].Normal,FRail[First].Normal),T));
end;

procedure TEscalatorModel.BuildBeltMarks(Travel: Double; var Mesh: TMeshBuilder);
var
  Length, Spacing, Distance: Double;
  Marks, I, Side: Integer;
  A, B: TRailPoint;
  P0, P1, P2, P3: TVec3;
begin
  Length := FRail[FRailCount-1].Distance;
  Marks := Max(1,Round(Length/44));
  Spacing := Length/Marks;
  // 傾斜区間で踏段と同じ移動量になるように、距離の単位を変換する。
  Distance := Wrap(Travel*FBeltTravelScale,Spacing);
  for I := 0 to Marks-1 do
  begin
    A := RailPointAt(Distance-0.65);
    B := RailPointAt(Distance+0.65);
    if ((A.Distance <= FReturnStart) or (A.Distance >= FReturnEnd)) and
      ((B.Distance <= FReturnStart) or (B.Distance >= FReturnEnd)) then
    begin
      P0 := Add(A.Position,Scale(A.Normal,RailThickness+0.12));
      P1 := P0;
      P2 := Add(B.Position,Scale(B.Normal,RailThickness+0.12));
      P3 := P2;
      for Side := -1 to 1 do
      begin
        if Side = 0 then Continue;
        P0.X := Side*FRailX-2.5;
        P1.X := Side*FRailX+2.5;
        P2.X := Side*FRailX+2.5;
        P3.X := Side*FRailX-2.5;
        Mesh.Face(FBeltMark,P0,P1,P2,P3);
      end;
    end;
    Distance := Distance+Spacing;
  end;
end;

procedure TEscalatorModel.BuildSteps(Phase: Double; var Mesh: TMeshBuilder);
const
  GroovePitch = 5.8;
  GrooveWidth = 1.25;
  GrooveDepth = 0.62;
  GrooveBevel = 0.18;
  BoundarySideWidth = 2.4;
var
  I: Integer;
  StartZ, Z0, Z1, Y, BottomY, X0, X1, LastX, TreadZ, RiserTop, TreadHalfWidth, Gap: Single;
begin
  Gap := 0.17;
  if FFlat then
  begin
    Gap := 0.34;
    Top(Mesh,FGrooveBottom,-FHalfStepWidth,FHalfStepWidth,0.64,FLowerComb,FUpperComb);
  end;
  StartZ := FLowerComb+Phase-FPitch;
  while StartZ < FUpperComb do
  begin
    // 踏面の高さは中央の走路位置から求める。床との交点で両端を切り詰める。
    Y := DeckY(StartZ+0.5*FPitch);
    Z0 := Max(FLowerComb,StartZ+Gap);
    Z1 := Min(FUpperComb,StartZ+FPitch-Gap);
    if Z1-Z0 > 0.002 then
    begin
      if FFlat then
      begin
        if StartZ+Gap >= FLowerComb then
          Top(Mesh,FGrooveBottom,-FHalfStepWidth,FHalfStepWidth,Y+0.6,
            Max(FLowerComb,StartZ-Gap),Z0);
      end else if StartZ+Gap >= FLowerComb then
      begin
        BottomY := Max(Y+1.15,DeckY(StartZ-0.5*FPitch)+0.55);
        RiserTop := Y;
        if FShowBoundary then
        begin
          RiserTop := Y+1.05;
          EndFace(Mesh,FColors[ecBoundary],-FHalfStepWidth,FHalfStepWidth,Y,RiserTop,Z0,False);
        end;
        EndFace(Mesh,FRiser,-FHalfStepWidth,FHalfStepWidth,RiserTop,BottomY,Z0,False);
        Top(Mesh,FGrooveBottom,-FHalfStepWidth,FHalfStepWidth,BottomY-0.06,
          Max(FLowerComb,StartZ-Gap),Z0);
      end;
      if not FFlat then
        EndFace(Mesh,FRiser,-FHalfStepWidth,FHalfStepWidth,Y,Y+1.15,Z1,True);
      TreadZ := Z0;
      if FShowBoundary and not FFlat then
      begin
        TreadZ := EnsureRange(StartZ+1.7,Z0,Z1);
        if TreadZ > Z0 then
          Top(Mesh,FColors[ecBoundary],-FHalfStepWidth,FHalfStepWidth,Y,Z0,TreadZ);
      end;
      if Z1 > TreadZ then
      begin
        TreadHalfWidth := FHalfStepWidth;
        if FShowBoundary then
        begin
          // 溝の外側に細い警戒帯を設け、手前の境界線と同じ面でつなぐ。
          TreadHalfWidth := FHalfStepWidth-BoundarySideWidth;
          Top(Mesh,FColors[ecBoundary],-FHalfStepWidth,-TreadHalfWidth,Y,TreadZ,Z1);
          Top(Mesh,FColors[ecBoundary],TreadHalfWidth,FHalfStepWidth,Y,TreadZ,Z1);
        end;
        LastX := -TreadHalfWidth;
        for I := 0 to FGrooves-1 do
        begin
          X0 := (I-0.5*(FGrooves-1))*GroovePitch-0.5*GrooveWidth;
          X1 := X0+GrooveWidth;
          Top(Mesh,FColors[ecStep],LastX,X0,Y,TreadZ,Z1);
          Mesh.Face(FGrooveWall,Vec(X0,Y,TreadZ),Vec(X0+GrooveBevel,Y+GrooveDepth,TreadZ),
            Vec(X0+GrooveBevel,Y+GrooveDepth,Z1),Vec(X0,Y,Z1));
          Top(Mesh,FGrooveBottom,X0+GrooveBevel,X1-GrooveBevel,Y+GrooveDepth,TreadZ,Z1);
          Mesh.Face(FGrooveWall,Vec(X1-GrooveBevel,Y+GrooveDepth,TreadZ),Vec(X1,Y,TreadZ),
            Vec(X1,Y,Z1),Vec(X1-GrooveBevel,Y+GrooveDepth,Z1));
          LastX := X1;
        end;
        Top(Mesh,FColors[ecStep],LastX,TreadHalfWidth,Y,TreadZ,Z1);
      end;
    end;
    StartZ := StartZ+FPitch;
  end;
end;

function TEscalatorModel.GetGlassMesh(Left: Boolean): TMeshBuilder;
begin
  Result := FGlassMesh[Left];
end;

function TEscalatorModel.SignalMesh(Direction: TTravelDirection): TMeshBuilder;
begin
  Result := FSignals[Direction];
end;

function TEscalatorModel.LabelMesh(Landing: TLanding; Direction: TTravelDirection): TMeshBuilder;
var
  TowardsUpper: Boolean;
begin
  // 運転中は上下とも乗客の進行方向に揃え、停止時はそれぞれの乗降口側から読む。
  TowardsUpper := (Direction = tdUp) or ((Direction = tdStopped) and (Landing = ldLower));
  Result := FLabels[Landing,TowardsUpper];
end;

procedure TEscalatorModel.Build(const Settings: TEscalatorSettings);
var
  Angle: Double;
  ApproachDepth: Single;
  Steps: Integer;
  Landing: TLanding;
  Direction: TTravelDirection;
begin
  Steps := EnsureRange(Settings.Steps,MinSteps,MaxSteps);
  FFlat := Settings.Flat;
  FPitch := StepPitch;
  ApproachDepth := Approach;
  Angle := DegToRad(EnsureRange(Settings.Incline,MinIncline,MaxIncline));
  if FFlat then
  begin
    FPitch := WalkwayPitch;
    ApproachDepth := FPitch;
    Angle := 0;
  end;
  FHalfStepWidth := 45;
  FGrooves := 13;
  if Settings.Width = ewSingle then
  begin
    FHalfStepWidth := 29;
    FGrooves := 9;
  end;
  FHalfBodyWidth := FHalfStepWidth+10;
  FRailX := FHalfStepWidth+6;
  for Landing := Low(TLanding) to High(TLanding) do
    FFloorLengths[Landing] := PlatformLength*Settings.FloorLength[Landing]/DefaultFloorLength;
  FPanel := Settings.Panel;
  FShowBoundary := Settings.ShowBoundary;
  FShowSignal := Settings.ShowSignal;
  FShowGround := Settings.ShowGround;
  FShowFoundation := Settings.ShowFoundation;
  FShowRail := Settings.ShowRail;
  FSignalTint := Settings.SignalTint;
  FColors := Settings.Colors;
  FShellInside := MixColor(FColors[ecPanel],0,0.30);
  FShellTop := MixColor(FColors[ecPanel],$FFFFFF,0.23);
  FShellDark := MixColor(FColors[ecPanel],0,0.53);
  FGlassColor := MixColor(FColors[ecPanel],$72ABB4,0.28);
  FUnderside := MixColor(FColors[ecBody],0,0.41);
  FFloorEdge := MixColor(FColors[ecFloor],0,0.40);
  FFloorSeam := MixColor(FColors[ecFloor],0,0.21);
  FCombSteel := MixColor(FColors[ecFloor],$FFFFFF,0.25);
  FGrooveWall := MixColor(FColors[ecStep],0,0.28);
  FGrooveBottom := MixColor(FColors[ecStep],0,0.45);
  FRiser := MixColor(FColors[ecStep],0,0.19);
  FBeltMark := MixColor(FColors[ecBelt],$FFFFFF,0.070);
  FRisePerRun := Tan(Angle);
  FBeltTravelScale := 1/Cos(Angle);
  // 踏面は中央の高さで水平に移動するため、端の最大高さまで側板で覆う。
  FSkirtTopOffset := Max(9,0.5*StepPitch*FRisePerRun+0.8);
  FUpperGrade := 0.5*Steps*FPitch;
  FLowerGrade := -FUpperGrade;
  FHalfRise := 0.5*(Steps*FPitch-Transition)*FRisePerRun;
  FLowerComb := FLowerGrade-ApproachDepth;
  FUpperComb := FUpperGrade+ApproachDepth;
  FFixedMesh.Clear;
  FGlassMesh[True].Clear;
  FGlassMesh[False].Clear;
  for Direction := Low(TTravelDirection) to High(TTravelDirection) do FSignals[Direction].Clear;
  BuildHousing;
  BuildLandings(Settings.FloorLabel);
  if FShowRail then BuildRail;
end;

function TEscalatorModel.PhaseOffset: Double;
begin
  if FFlat then Exit(0.33*WalkwayPitch);
  Result := TreadPhaseOffset;
end;

procedure TEscalatorModel.BuildMoving(Travel: Double; var Mesh: TMeshBuilder);
begin
  Mesh.Clear;
  BuildSteps(Wrap(Travel+PhaseOffset,FPitch),Mesh);
  if FShowRail then BuildBeltMarks(Travel,Mesh);
end;

end.
