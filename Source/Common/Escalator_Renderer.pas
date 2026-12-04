unit Escalator_Renderer;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 階段演出の透視投影と深度付きスパン描画を施設・踏段・背景画像に使う。

{$POINTERMATH ON}

interface

uses AviUtl2FilterTypes, Escalator_Settings, Escalator_Scene, Escalator_Mesh,
  Escalator_Model, Escalator_World, Escalator_Image, Motion_Gaze;

type
  TSurface = (sfSolid, sfOpening, sfTexture, sfGlass);
  TCameraVertex = record
    Position: TVec3;
    U, V, Cut: Single;
  end;
  TClipPolygon = array[0..5] of TCameraVertex;

  TEscalatorRenderer = class
  private
    FMain, FOpposite, FContinuation: TEscalatorModel;
    FMainMoving, FOppositeMoving, FContinuationMoving, FConcourse, FAirportExit: TMeshBuilder;
    FWorld: TStationWorld;
    FMeshValid: Boolean;
    FWorldSettings: TWorldSettings;
    FTexture: TFrontImage;
    FPixels: TArray<Cardinal>;
    FDepth: TArray<Single>;
    FWidth, FHeight: Integer;
    FEye, FForward, FRight, FUp: TVec3;
    FFocal, FCenterX, FCenterY: Double;
    FImageZ, FGlassCut: Single;
    FImageTint: Cardinal;
    procedure UpdateWorld(const Settings: TWorldSettings; OpenLandings: Boolean);
    procedure SetCamera(const Pose: TScenePose; const Gaze: TGazeOffset);
    procedure Clear(const Settings: TSceneSettings);
    procedure DrawMesh(const Mesh: TMeshBuilder; OffsetX: Single; Surface: TSurface;
      OffsetY: Single = 0; OffsetZ: Single = 0; ForwardSign: Single = 1);
    procedure DrawQuad(const A, B, C, D: TVec3; Surface: TSurface);
    procedure DrawTriangle(const A, B, C: TCameraVertex; Color: Cardinal; Surface: TSurface);
    procedure Rasterize(const A, B, C: TCameraVertex; Color: Cardinal; Surface: TSurface);
    procedure DrawFlight(Model: TEscalatorModel; const Moving: TMeshBuilder;
      Signal, Labels: TTravelDirection; X, Y: Single; ForwardSign: Integer);
    procedure DrawGlass;
    procedure DrawOpening(EndZ: Single);
    procedure DrawBackground(const Settings: TSceneSettings; const Pose: TScenePose; EndZ: Single);
  public
    constructor Create;
    destructor Destroy; override;
    // RGBA のバッファは次の Render またはレンダラー解放まで有効。
    function Render(Width, Height: Integer; const Settings: TSceneSettings;
      Clock: Double; Running: Boolean): PPIXEL_RGBA;
  end;

implementation

uses System.Math, System.SysUtils, Escalator_Concourse, Escalator_Mall, Escalator_Airport, Escalator_Walkway;

const
  NearPlane: Single = 8.5;

type
  TProjectedPoint = record
    X, Y, InvZ, UZ, VZ: Double;
  end;
  PVertex = ^TVertexColorNorm;
  TGlassPane = record
    Mesh: TMeshBuilder;
    Center, OffsetX, OffsetY: Single;
    ForwardSign: Integer;
  end;

function PixelBound(Position: Double; Limit: Integer): Integer; inline;
begin
  if Position <= 0.5 then Exit(0);
  if Position >= Limit+0.5 then Exit(Limit);
  Result := Trunc(Position-0.5);
  if Result+0.5 < Position then Inc(Result);
end;

function RGBA(Color: Cardinal): Cardinal; inline;
begin
  Result := $FF000000 or ((Color and $FF) shl 16) or (Color and $FF00) or (Color shr 16);
end;

function TintRGBA(Pixel, Tint: Cardinal): Cardinal; inline;
begin
  Result := (Pixel and $FF000000) or (TintColor(Pixel and $FFFFFF,Tint) and $FFFFFF);
end;

function Over(Src, Dst: Cardinal): Cardinal; inline;
var
  Weight: Cardinal;
  RB, GA: Cardinal;
begin
  // 乗算済み RGBA の source-over。交互のチャンネルをまとめて計算する。
  Weight := 256-(Src shr 24);
  RB := ((Dst and $00FF00FF)*Weight shr 8) and $00FF00FF;
  GA := (((Dst shr 8) and $00FF00FF)*Weight) and $FF00FF00;
  Result := Src+(RB or GA);
end;

function StraightRGBA(Color: Cardinal): Cardinal; inline;
var
  Alpha: Cardinal;
begin
  Alpha := Color shr 24;
  if Alpha in [0,255] then Exit(Color);
  Result := (Color and $FF000000) or
    (((((Color shr 16) and $FF)*255+Alpha div 2) div Alpha) shl 16) or
    (((((Color shr 8) and $FF)*255+Alpha div 2) div Alpha) shl 8) or
    (((Color and $FF)*255+Alpha div 2) div Alpha);
end;

constructor TEscalatorRenderer.Create;
begin
  inherited;
  FMain := TEscalatorModel.Create;
  FOpposite := TEscalatorModel.Create;
end;

destructor TEscalatorRenderer.Destroy;
begin
  FContinuation.Free;
  FOpposite.Free;
  FMain.Free;
  inherited;
end;

procedure TEscalatorRenderer.UpdateWorld(const Settings: TWorldSettings; OpenLandings: Boolean);
var
  Other: TEscalatorSettings;
  SameSettings: Boolean;
begin
  SameSettings := FMeshValid and Settings.SameAs(FWorldSettings);
  if SameSettings and (FWorld.OpenLandings = OpenLandings) then Exit;
  FMeshValid := False;
  if not SameSettings then
  begin
    FMain.Build(Settings.Machine);
    if Settings.Parts[spOpposite].Enabled then
    begin
      Other := Settings.Machine;
      Other.Colors[ecPanel] := Settings.Parts[spOpposite].Color;
      if Settings.Kind <> skAirport then FOpposite.Build(Other);
      if Settings.Kind in [skMall,skAirport] then
      begin
        if FContinuation = nil then FContinuation := TEscalatorModel.Create;
        Other.FloorLabel[ldLower] := '';
        Other.FloorLabel[ldUpper] := '';
        FContinuation.Build(Other);
      end;
    end;
  end;
  case Settings.Kind of
    skStation: BuildWorld(Settings,FMain,OpenLandings,FWorld);
    skMall, skAirport: BuildMallWorld(Settings,FMain,OpenLandings,FWorld);
    skWalkway: BuildWalkwayWorld(Settings,FMain,OpenLandings,FWorld);
  end;
  FConcourse.Clear;
  FAirportExit.Clear;
  if OpenLandings and Settings.Parts[spDistant].Enabled then
    case Settings.Kind of
      skStation, skWalkway: BuildConcourse(FConcourse,Settings,FWorld.CeilingHeight,
        (FWorld.LandingRightX-FWorld.LandingLeftX)*0.5);
      skMall: BuildMallBackdrop(FConcourse,Settings,(FWorld.LandingRightX-FWorld.LandingLeftX)*0.5);
      skAirport:
        begin
          BuildAirportBackdrop(FConcourse,Settings,(FWorld.LandingRightX-FWorld.LandingLeftX)*0.5,True);
          BuildAirportBackdrop(FAirportExit,Settings,(FWorld.LandingRightX-FWorld.LandingLeftX)*0.5,False);
        end;
    end;
  FWorldSettings := Settings;
  FMeshValid := True;
end;

procedure TEscalatorRenderer.SetCamera(const Pose: TScenePose; const Gaze: TGazeOffset);
var
  Pitch, Yaw, SP, CP, SY, CY: Double;
  Basis: TVec3;
begin
  FCenterX := FWidth*0.5;
  FCenterY := FHeight*0.5;
  FFocal := Min(FHeight*0.902,FWidth*1.18);
  Pitch := ArcTan(Pose.VanishingY*FHeight/(100*FFocal));
  SinCos(Pitch,SP,CP);
  Yaw := ArcTan(-Pose.VanishingX*FWidth*CP/(100*FFocal));
  // 元の消失点から求めた方向にだけ相対角を足し、視点位置には反映しない。
  if Gaze.Pitch <> 0 then SinCos(Pitch+DegToRad(Gaze.Pitch),SP,CP);
  SinCos(Yaw+DegToRad(Gaze.Yaw),SY,CY);
  Basis := Vec(Pose.ForwardSign*SY,0,Pose.ForwardSign*CY);
  FRight := Vec(Pose.ForwardSign*CY,0,-Pose.ForwardSign*SY);
  FForward := Add(Scale(Basis,CP),Vec(0,-SP,0));
  FUp := Add(Scale(Basis,-SP),Vec(0,-CP,0));
  FEye := Vec(Pose.X,Pose.Y,Pose.Z);
end;

procedure TEscalatorRenderer.Clear(const Settings: TSceneSettings);
var
  I: Integer;
  Color: Cardinal;
begin
  FillChar(FDepth[0],Length(FDepth)*SizeOf(Single),0);
  if Settings.Background then
  begin
    Color := RGBA(Settings.BackgroundColor);
    for I := 0 to High(FPixels) do FPixels[I] := Color;
  end else
    FillChar(FPixels[0],Length(FPixels)*SizeOf(Cardinal),0);
end;

procedure TEscalatorRenderer.Rasterize(const A, B, C: TCameraVertex; Color: Cardinal; Surface: TSurface);
var
  P0, P1, P2, Swap: TProjectedPoint;
  Area, DepthDX, DepthDY, UDX, UDY, VDX, VDY, LongSlope: Double;
  MidOnLeft: Boolean;

  function Project(const P: TCameraVertex): TProjectedPoint;
  begin
    Result.InvZ := 1.0/P.Position.Z;
    Result.X := FCenterX+FFocal*P.Position.X*Result.InvZ;
    Result.Y := FCenterY-FFocal*P.Position.Y*Result.InvZ;
    Result.UZ := P.U*Result.InvZ;
    Result.VZ := P.V*Result.InvZ;
  end;

  procedure DrawSpans(const First, Last: TProjectedPoint);
  var
    Y, X, L, R, Row, StartY, EndY: Integer;
    ShortSlope, LongX, ShortX, UZ, VZ, DX, DY, Reciprocal: Double;
    Z, DZ: Single;
    Depth: PSingle;
    Pixels: PCardinal;
    Src: Cardinal;
  begin
    if Last.Y-First.Y <= 1E-9 then Exit;
    StartY := PixelBound(First.Y,FHeight);
    EndY := PixelBound(Last.Y,FHeight);
    if StartY >= EndY then Exit;
    ShortSlope := (Last.X-First.X)/(Last.Y-First.Y);
    LongX := P0.X+(StartY+0.5-P0.Y)*LongSlope;
    ShortX := First.X+(StartY+0.5-First.Y)*ShortSlope;
    Row := StartY*FWidth;
    DZ := DepthDX;
    for Y := StartY to EndY-1 do
    begin
      if MidOnLeft then
      begin
        L := PixelBound(ShortX,FWidth);
        R := PixelBound(LongX,FWidth);
      end else
      begin
        L := PixelBound(LongX,FWidth);
        R := PixelBound(ShortX,FWidth);
      end;
      if L < R then
      begin
        Pixels := @FPixels[Row+L];
        if Surface = sfOpening then
          FillChar(Pixels^,(R-L)*SizeOf(Cardinal),0)
        else
        begin
          DX := L+0.5-P0.X;
          DY := Y+0.5-P0.Y;
          Z := P0.InvZ+DX*DepthDX+DY*DepthDY;
          Depth := @FDepth[Row+L];
          case Surface of
            sfSolid:
              for X := L to R-1 do
              begin
                if Z > Depth^ then
                begin
                  Depth^ := Z;
                  Pixels^ := Color;
                end;
                Inc(Depth);
                Inc(Pixels);
                Z := Z+DZ;
              end;
            sfGlass:
              for X := L to R-1 do
              begin
                if Z > Depth^ then Pixels^ := Over(Color,Pixels^);
                Inc(Depth);
                Inc(Pixels);
                Z := Z+DZ;
              end;
            sfTexture:
              begin
                UZ := P0.UZ+DX*UDX+DY*UDY;
                VZ := P0.VZ+DX*VDX+DY*VDY;
                for X := L to R-1 do
                begin
                  if Z > Depth^ then
                  begin
                    Reciprocal := 1.0/Z;
                    Src := FTexture.Sample(UZ*Reciprocal,VZ*Reciprocal);
                    if FImageTint <> $FFFFFF then Src := TintRGBA(Src,FImageTint);
                    if Src shr 24 = 255 then Pixels^ := Src
                    else if Src shr 24 <> 0 then Pixels^ := Over(Src,Pixels^);
                  end;
                  Inc(Depth);
                  Inc(Pixels);
                  Z := Z+DZ;
                  UZ := UZ+UDX;
                  VZ := VZ+VDX;
                end;
              end;
          end;
        end;
      end;
      LongX := LongX+LongSlope;
      ShortX := ShortX+ShortSlope;
      Inc(Row,FWidth);
    end;
  end;

begin
  P0 := Project(A);
  P1 := Project(B);
  P2 := Project(C);
  if (Max(P0.X,Max(P1.X,P2.X)) < 0.5) or
    (Min(P0.X,Min(P1.X,P2.X)) > FWidth-0.5) then Exit;
  if P0.Y > P1.Y then begin Swap := P0; P0 := P1; P1 := Swap; end;
  if P1.Y > P2.Y then begin Swap := P1; P1 := P2; P2 := Swap; end;
  if P0.Y > P1.Y then begin Swap := P0; P0 := P1; P1 := Swap; end;
  if (P0.Y > FHeight-0.5) or (P2.Y < 0.5) or (P2.Y-P0.Y <= 1E-9) then Exit;

  Area := (P1.X-P0.X)*(P2.Y-P0.Y)-(P2.X-P0.X)*(P1.Y-P0.Y);
  if Abs(Area) < 1E-6 then Exit;
  // 投影後は逆深度と UV / Z が線形になるため、画素で透視補正できる。
  DepthDX := ((P1.InvZ-P0.InvZ)*(P2.Y-P0.Y)-(P2.InvZ-P0.InvZ)*(P1.Y-P0.Y))/Area;
  DepthDY := ((P1.X-P0.X)*(P2.InvZ-P0.InvZ)-(P2.X-P0.X)*(P1.InvZ-P0.InvZ))/Area;
  UDX := 0;
  UDY := 0;
  VDX := 0;
  VDY := 0;
  if Surface = sfTexture then
  begin
    UDX := ((P1.UZ-P0.UZ)*(P2.Y-P0.Y)-(P2.UZ-P0.UZ)*(P1.Y-P0.Y))/Area;
    UDY := ((P1.X-P0.X)*(P2.UZ-P0.UZ)-(P2.X-P0.X)*(P1.UZ-P0.UZ))/Area;
    VDX := ((P1.VZ-P0.VZ)*(P2.Y-P0.Y)-(P2.VZ-P0.VZ)*(P1.Y-P0.Y))/Area;
    VDY := ((P1.X-P0.X)*(P2.VZ-P0.VZ)-(P2.X-P0.X)*(P1.VZ-P0.VZ))/Area;
  end;
  LongSlope := (P2.X-P0.X)/(P2.Y-P0.Y);
  MidOnLeft := Area < 0;
  DrawSpans(P0,P1);
  DrawSpans(P1,P2);
end;

function Clip(const Input: TClipPolygon; Count: Integer; ImagePlane: Boolean;
  out Output: TClipPolygon): Integer;

  function Distance(const Vertex: TCameraVertex): Single;
  begin
    if ImagePlane then Result := Vertex.Cut
    else Result := Vertex.Position.Z-NearPlane;
  end;

var
  I: Integer;
  Prev, Next: TCameraVertex;
  A, B, T: Single;
begin
  Result := 0;
  Prev := Input[Count-1];
  A := Distance(Prev);
  for I := 0 to Count-1 do
  begin
    Next := Input[I];
    B := Distance(Next);
    if (A < 0) <> (B < 0) then
    begin
      T := A/(A-B);
      Output[Result].Position := Add(Prev.Position,Scale(Subtract(Next.Position,Prev.Position),T));
      if not ImagePlane then Output[Result].Position.Z := NearPlane;
      Output[Result].U := Prev.U+(Next.U-Prev.U)*T;
      Output[Result].V := Prev.V+(Next.V-Prev.V)*T;
      Output[Result].Cut := 0;
      Inc(Result);
    end;
    if B >= 0 then
    begin
      Output[Result] := Next;
      Inc(Result);
    end;
    Prev := Next;
    A := B;
  end;
end;

procedure TEscalatorRenderer.DrawTriangle(const A, B, C: TCameraVertex; Color: Cardinal; Surface: TSurface);
var
  Input, Partial, Clipped: TClipPolygon;
  Count, I: Integer;
begin
  if (Surface = sfGlass) and (FGlassCut <> 0) then
  begin
    if (A.Cut < 0) and (B.Cut < 0) and (C.Cut < 0) then Exit;
    if (A.Cut < 0) or (B.Cut < 0) or (C.Cut < 0) then
    begin
      Input[0] := A;
      Input[1] := B;
      Input[2] := C;
      Count := Clip(Input,3,True,Partial);
      for I := 0 to Count-1 do Input[I] := Partial[I];
      Count := Clip(Input,Count,False,Clipped);
      for I := 1 to Count-2 do Rasterize(Clipped[0],Clipped[I],Clipped[I+1],Color,Surface);
      Exit;
    end;
  end;
  if (A.Position.Z >= NearPlane) and (B.Position.Z >= NearPlane) and
    (C.Position.Z >= NearPlane) then
  begin
    Rasterize(A,B,C,Color,Surface);
    Exit;
  end;
  if (A.Position.Z < NearPlane) and (B.Position.Z < NearPlane) and
    (C.Position.Z < NearPlane) then Exit;
  Input[0] := A;
  Input[1] := B;
  Input[2] := C;
  Count := Clip(Input,3,False,Clipped);
  for I := 1 to Count-2 do Rasterize(Clipped[0],Clipped[I],Clipped[I+1],Color,Surface);
end;

function CameraVertex(const Point, Right, Up, Forward: TVec3; U, V, Cut: Single): TCameraVertex; inline;
begin
  Result.Position := Vec(Dot(Point,Right),Dot(Point,Up),Dot(Point,Forward));
  Result.U := U;
  Result.V := V;
  Result.Cut := Cut;
end;

function Facing(const A, B, C: TVec3): Boolean; inline;
begin
  // 頂点配列は SDK と同じ時計回り。頂点法線は色の計算に使われている。
  Result := A.X*(B.Y*C.Z-B.Z*C.Y)+A.Y*(B.Z*C.X-B.X*C.Z)+A.Z*(B.X*C.Y-B.Y*C.X) > 0;
end;

function VertexColor(P: PVertex): Cardinal; inline;
begin
  Result := Cardinal(Round((P[0].R+P[1].R+P[2].R)*85)) or
    (Cardinal(Round((P[0].G+P[1].G+P[2].G)*85)) shl 8) or
    (Cardinal(Round((P[0].B+P[1].B+P[2].B)*85)) shl 16) or
    (Cardinal(Round(P[0].A*255)) shl 24);
end;

procedure TEscalatorRenderer.DrawMesh(const Mesh: TMeshBuilder; OffsetX: Single; Surface: TSurface;
  OffsetY, OffsetZ, ForwardSign: Single);
var
  I: Integer;
  P: PVertex;
  A, B, C: TVec3;

  function Relative(const V: TVertexColorNorm): TVec3;
  begin
    Result := Vec(ForwardSign*V.X+OffsetX-FEye.X,V.Y+OffsetY-FEye.Y,ForwardSign*V.Z+OffsetZ-FEye.Z);
  end;

  function Transform(const Point: TVec3): TCameraVertex;
  begin
    Result := CameraVertex(Point,FRight,FUp,FForward,0,0,FGlassCut*(Point.Z+FEye.Z-FImageZ));
  end;

begin
  if Mesh.Count = 0 then Exit;
  P := @Mesh.Vertices[0];
  for I := 1 to Mesh.Count div 3 do
  begin
    A := Relative(P[0]);
    B := Relative(P[1]);
    C := Relative(P[2]);
    if Facing(A,B,C) then
      DrawTriangle(Transform(A),Transform(B),Transform(C),VertexColor(P),Surface);
    Inc(P,3);
  end;
end;

procedure TEscalatorRenderer.DrawQuad(const A, B, C, D: TVec3; Surface: TSurface);
var
  V0, V1, V2, V3: TCameraVertex;
begin
  V0 := CameraVertex(Subtract(A,FEye),FRight,FUp,FForward,0,0,0);
  V1 := CameraVertex(Subtract(B,FEye),FRight,FUp,FForward,1,0,0);
  V2 := CameraVertex(Subtract(C,FEye),FRight,FUp,FForward,1,1,0);
  V3 := CameraVertex(Subtract(D,FEye),FRight,FUp,FForward,0,1,0);
  DrawTriangle(V0,V1,V2,0,Surface);
  DrawTriangle(V0,V2,V3,0,Surface);
end;

procedure TEscalatorRenderer.DrawFlight(Model: TEscalatorModel; const Moving: TMeshBuilder;
  Signal, Labels: TTravelDirection; X, Y: Single; ForwardSign: Integer);
var
  Landing: TLanding;
begin
  DrawMesh(Model.FixedMesh,X,sfSolid,Y,0,ForwardSign);
  DrawMesh(Moving,X,sfSolid,Y,0,ForwardSign);
  DrawMesh(Model.Signals[Signal],X,sfSolid,Y,0,ForwardSign);
  for Landing := Low(TLanding) to High(TLanding) do
    DrawMesh(Model.FloorLabels[Landing,Labels],X,sfSolid,Y,0,ForwardSign);
end;

procedure TEscalatorRenderer.DrawGlass;
var
  Panes: array[0..7] of TGlassPane;
  Count, I, J: Integer;
  Swap: TGlassPane;

  procedure AddPane(const Mesh: TMeshBuilder; Center, X, Y: Single; ForwardSign: Integer);
  begin
    if Mesh.Count = 0 then Exit;
    Panes[Count].Mesh := Mesh;
    Panes[Count].Center := ForwardSign*Center+X;
    Panes[Count].OffsetX := X;
    Panes[Count].OffsetY := Y;
    Panes[Count].ForwardSign := ForwardSign;
    Inc(Count);
  end;

  procedure AddFlightPanes(Model: TEscalatorModel; X, Y: Single; ForwardSign: Integer);
  begin
    AddPane(Model.GlassMesh[True],-Model.RailX,X,Y,ForwardSign);
    AddPane(Model.GlassMesh[False],Model.RailX,X,Y,ForwardSign);
  end;

begin
  Count := 0;
  AddFlightPanes(FMain,0,0,1);
  if FWorld.HasOppositeFlight then
    AddFlightPanes(FOpposite,FWorld.OppositeX,0,FWorld.OppositeForwardSign);
  if FWorld.ContinuationRise > 0 then
  begin
    AddFlightPanes(FContinuation,FWorld.ContinuationX,-FWorld.ContinuationRise,FWorld.OppositeForwardSign);
    if FWorld.HasLowerContinuation then
      AddFlightPanes(FContinuation,FWorld.ContinuationX,FWorld.ContinuationRise,FWorld.OppositeForwardSign);
  end;
  // 同じ視線に重なる欄干は平行な面なので、X 方向の距離で順序が確定する。
  for I := 1 to Count-1 do
  begin
    J := I;
    while (J > 0) and (Abs(Panes[J].Center-FEye.X) > Abs(Panes[J-1].Center-FEye.X)) do
    begin
      Swap := Panes[J-1];
      Panes[J-1] := Panes[J];
      Panes[J] := Swap;
      Dec(J);
    end;
  end;
  for I := 0 to Count-1 do
    DrawMesh(Panes[I].Mesh,Panes[I].OffsetX,sfGlass,Panes[I].OffsetY,0,Panes[I].ForwardSign);
end;

procedure TEscalatorRenderer.DrawOpening(EndZ: Single);
var
  FloorY, RoofY: Single;
begin
  FloorY := FMain.DeckY(EndZ)-0.35;
  RoofY := FloorY-FWorld.CeilingHeight;
  DrawQuad(Vec(FWorld.LandingLeftX,RoofY,EndZ),Vec(FWorld.LandingRightX,RoofY,EndZ),
    Vec(FWorld.LandingRightX,FloorY,EndZ),Vec(FWorld.LandingLeftX,FloorY,EndZ),sfOpening);
end;

procedure TEscalatorRenderer.DrawBackground(const Settings: TSceneSettings; const Pose: TScenePose; EndZ: Single);
var
  Scale, HalfW, HalfH, CenterX, CenterY: Single;
begin
  FImageZ := EndZ+Pose.ForwardSign*(Settings.BackgroundZ+8);
  CenterX := (FWorld.LeftX+FWorld.RightX)*0.5+Pose.ForwardSign*Settings.BackgroundX;
  CenterY := FMain.DeckY(EndZ)-0.5*FWorld.CeilingHeight-Settings.BackgroundY;
  Scale := Settings.BackgroundScale*Min((FWorld.RightX-FWorld.LeftX)/FTexture.Width,
    FWorld.CeilingHeight/FTexture.Height);
  HalfW := FTexture.Width*Scale*Pose.ForwardSign*0.5;
  HalfH := FTexture.Height*Scale*0.5;
  FImageTint := RGBA(Settings.World.Parts[spDistant].Color) and $FFFFFF;

  // 画像面で欄干を分割し、透明画素を含む画像の手前と奥を別々に合成する。
  FGlassCut := Sign(FImageZ-FEye.Z);
  if FGlassCut = 0 then FGlassCut := Pose.ForwardSign;
  DrawGlass;
  DrawQuad(Vec(CenterX-HalfW,CenterY-HalfH,FImageZ),Vec(CenterX+HalfW,CenterY-HalfH,FImageZ),
    Vec(CenterX+HalfW,CenterY+HalfH,FImageZ),Vec(CenterX-HalfW,CenterY+HalfH,FImageZ),sfTexture);
  FGlassCut := -FGlassCut;
  DrawGlass;
  FGlassCut := 0;
end;

function TEscalatorRenderer.Render(Width, Height: Integer; const Settings: TSceneSettings;
  Clock: Double; Running: Boolean): PPIXEL_RGBA;
var
  Pose: TScenePose;
  Concourse: ^TMeshBuilder;
  EndZ: Single;
  ShowBackdrop, ShowConcourse: Boolean;
  I: Integer;
  OppositeLabels: TTravelDirection;
begin
  Result := nil;
  if (Width <= 0) or (Height <= 0) or (Width > MaxDimension) or (Height > MaxDimension) or
    (Int64(Width)*Height > MaxPixels) then Exit;
  FWidth := Width;
  FHeight := Height;
  SetLength(FPixels,Width*Height);
  SetLength(FDepth,Width*Height);
  FTexture.Update(Settings.BackgroundPath);
  UpdateWorld(Settings.World,FTexture.Width = 0);
  ShowBackdrop := Settings.World.Parts[spDistant].Enabled and (FTexture.Width > 0);
  Pose := ScenePose(Settings,FMain,Clock,Running);
  Concourse := @FConcourse;
  if (Settings.World.Kind = skAirport) and (Pose.ForwardSign < 0) then Concourse := @FAirportExit;
  ShowConcourse := Settings.Background and (Concourse^.Count > 0);
  SetCamera(Pose,Settings.Gaze);
  FGlassCut := 0;
  Clear(Settings);
  if Settings.Background and not ShowConcourse then
  begin
    DrawOpening(FWorld.LowerZ);
    DrawOpening(FWorld.UpperZ);
  end;
  FMain.BuildMoving(Pose.TreadTravel,FMainMoving);
  DrawFlight(FMain,FMainMoving,Pose.MainSignal,Settings.Direction,0,0,1);
  if FWorld.HasOppositeFlight then
  begin
    FOpposite.BuildMoving(-Pose.TreadTravel,FOppositeMoving);
    OppositeLabels := Settings.Direction;
    if (FWorld.OppositeForwardSign < 0) or (Settings.World.Kind = skWalkway) then
    begin
      // 隣の走路の床文字を、その走路の進行方向から読める向きにする。
      if Settings.Direction = tdUp then OppositeLabels := tdDown
      else OppositeLabels := tdUp;
    end;
    DrawFlight(FOpposite,FOppositeMoving,Pose.OppositeSignal,OppositeLabels,
      FWorld.OppositeX,0,FWorld.OppositeForwardSign);
  end;
  if FWorld.ContinuationRise > 0 then
  begin
    FContinuation.BuildMoving(Pose.TreadTravel,FContinuationMoving);
    DrawFlight(FContinuation,FContinuationMoving,Pose.MainSignal,Settings.Direction,
      FWorld.ContinuationX,-FWorld.ContinuationRise,FWorld.OppositeForwardSign);
    if FWorld.HasLowerContinuation then
      DrawFlight(FContinuation,FContinuationMoving,Pose.MainSignal,Settings.Direction,
        FWorld.ContinuationX,FWorld.ContinuationRise,FWorld.OppositeForwardSign);
  end;
  DrawMesh(FWorld.Mesh,0,sfSolid);
  EndZ := FWorld.UpperZ;
  if Pose.ForwardSign < 0 then EndZ := FWorld.LowerZ;
  if ShowConcourse then
    DrawMesh(Concourse^,(FWorld.LeftX+FWorld.RightX)*0.5+Pose.ForwardSign*Settings.BackgroundX,
      sfSolid,FMain.DeckY(EndZ)-0.35-Settings.BackgroundY,
      EndZ+Pose.ForwardSign*Settings.BackgroundZ,Pose.ForwardSign);
  if ShowBackdrop then DrawBackground(Settings,Pose,EndZ)
  else DrawGlass;
  if (ShowBackdrop and FTexture.HasAlpha) or
    (Settings.World.Machine.ShowRail and (Settings.World.Machine.Panel = pkGlass)) then
    for I := 0 to High(FPixels) do FPixels[I] := StraightRGBA(FPixels[I]);
  Result := PPIXEL_RGBA(@FPixels[0]);
end;

end.
