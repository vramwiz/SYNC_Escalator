unit Escalator_Renderer;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 法線付きの 3D 頂点をホストの Direct3D 描画へ送る。

interface

uses
  System.Generics.Defaults, AviUtl2FilterTypes, Escalator_Mesh, Escalator_Model,
  Escalator_Settings;

type
  TMeshPart = (mpFixed, mpMoving, mpSignal, mpLabelLower, mpLabelUpper, mpGlass);
  TEscalatorMeshes = array[TMeshPart] of TMeshBuilder;
  TDepthTriangle = record
    Part: TMeshPart;
    Offset: Integer;
    Depth: Single;
  end;

  TEscalatorRenderer = class
  private
    FModel: TEscalatorModel;
    FMoving: TMeshBuilder;
    FSettings: TEscalatorSettings;
    FAnchorWidth, FAnchorHeight: Integer;
    FTravel: Double;
    FDirection: TTravelDirection;
    FModelReady, FMovingReady, FSortedValid: Boolean;
    FSortedAxis: TVec3;
    FDepthItems: TArray<TDepthTriangle>;
    FSortedVertices: TArray<TVertexColorNorm>;
    FComparer: IComparer<TDepthTriangle>;
    procedure UpdateModel(const Settings: TEscalatorSettings; Travel: Double;
      Direction: TTravelDirection);
    procedure SortForOutput(const Axis: TVec3; const Meshes: TEscalatorMeshes);
  public
    constructor Create;
    destructor Destroy; override;
    // 頂点バッファはエフェクトごとに所有する。Video はコールバック中のみ借用する。
    procedure Draw(Video: PFILTER_PROC_VIDEO; const Settings: TEscalatorSettings;
      Travel: Double; Direction: TTravelDirection; CameraAPIAvailable: Boolean);
  end;

implementation

uses
  System.Math, System.SysUtils, System.Generics.Collections;

const
  WhitePixel: TPIXEL_RGBA = (R:255; G:255; B:255; A:255);
  ObjectFlagCameraTarget = 4;
  MaxDrawVertices = 12288; // 三角形リストなので 3 の倍数

function CompareDepth(const A, B: TDepthTriangle): Integer;
begin
  if A.Depth > B.Depth then Exit(-1);
  if A.Depth < B.Depth then Exit(1);
  Result := Ord(A.Part)-Ord(B.Part);
  if Result = 0 then Result := A.Offset-B.Offset;
end;

constructor TEscalatorRenderer.Create;
begin
  inherited;
  FModel := TEscalatorModel.Create;
  FComparer := TComparer<TDepthTriangle>.Construct(CompareDepth);
end;

destructor TEscalatorRenderer.Destroy;
begin
  FModel.Free;
  inherited;
end;

procedure TEscalatorRenderer.UpdateModel(const Settings: TEscalatorSettings;
  Travel: Double; Direction: TTravelDirection);
var
  Fixed: TMeshBuilder;
  Vertices: TArray<TVertexColorNorm>;
  W, H: Single;
  I: Integer;
begin
  if FDirection <> Direction then
  begin
    FSortedValid := False;
    FDirection := Direction;
  end;

  // 速度や方向だけで固定モデルを作り直さない。表示灯は事前生成済みの状態を選ぶ。
  if not FModelReady or not FSettings.SameAs(Settings) then
  begin
    FModelReady := False;
    FMovingReady := False;
    FSortedValid := False;
    FModel.Build(Settings);
    Fixed := FModel.FixedMesh;
    Vertices := Fixed.Vertices;
    W := 0;
    H := 0;
    for I := 0 to Fixed.Count-1 do
    begin
      W := Max(W,Abs(Vertices[I].X));
      H := Max(H,Abs(Vertices[I].Y));
    end;
    FAnchorWidth := Ceil(2*W)+2;
    FAnchorHeight := Ceil(2*H)+2;
    FSettings := Settings;
    FModelReady := True;
  end;

  if FMovingReady and (FTravel = Travel) then Exit;
  FMovingReady := False;
  FSortedValid := False;
  FModel.BuildMoving(Travel,FMoving);
  FTravel := Travel;
  FMovingReady := True;
end;

procedure TEscalatorRenderer.SortForOutput(const Axis: TVec3; const Meshes: TEscalatorMeshes);
var
  Part: TMeshPart;
  Buffers: array[TMeshPart] of TArray<TVertexColorNorm>;
  I, J, Count, Slot: Integer;
  A, B, C: ^TVertexColorNorm;
  Item: TDepthTriangle;
begin
  // 深度を使えない経路では、同じ描画方向・ポーズの並べ替え結果を再利用する。
  if FSortedValid and CompareMem(@FSortedAxis,@Axis,SizeOf(Axis)) then Exit;
  Count := 0;
  for Part := Low(Meshes) to High(Meshes) do
  begin
    Buffers[Part] := Meshes[Part].Vertices;
    Inc(Count,Meshes[Part].Count div 3);
  end;
  if Length(FDepthItems) < Count then SetLength(FDepthItems,Count);
  SetLength(FSortedVertices,Count*3);
  Slot := 0;
  for Part := Low(Meshes) to High(Meshes) do
    for J := 0 to Meshes[Part].Count div 3-1 do
    begin
      A := @Buffers[Part][J*3];
      B := @Buffers[Part][J*3+1];
      C := @Buffers[Part][J*3+2];
      FDepthItems[Slot].Part := Part;
      FDepthItems[Slot].Offset := J*3;
      FDepthItems[Slot].Depth := (A^.X+B^.X+C^.X)*Axis.X +
        (A^.Y+B^.Y+C^.Y)*Axis.Y+(A^.Z+B^.Z+C^.Z)*Axis.Z;
      Inc(Slot);
    end;
  TArray.Sort<TDepthTriangle>(FDepthItems,FComparer,0,Count);
  for I := 0 to Count-1 do
  begin
    Item := FDepthItems[I];
    Move(Buffers[Item.Part][Item.Offset],FSortedVertices[I*3],3*SizeOf(TVertexColorNorm));
  end;
  FSortedAxis := Axis;
  FSortedValid := True;
end;

function DepthAxis(const Output: TOBJECT_IMAGE_PARAM): TVec3;
var
  SX, CX, SY, CY: Double;
begin
  // 標準描画の回転・各軸の拡大率を適用したときの Z 成分。
  SinCos(DegToRad(Output.RX),SX,CX);
  SinCos(DegToRad(Output.RY),SY,CY);
  Result := Vec(-SY*Output.SX,SX*CY*Output.SY,CX*CY*Output.SZ);
end;

function Submit(Video: PFILTER_PROC_VIDEO; const Vertices: TArray<TVertexColorNorm>;
  VertexCount: Integer): Boolean;
var
  Offset, Count: Integer;
begin
  Offset := 0;
  while Offset < VertexCount do
  begin
    Count := Min(MaxDrawVertices,VertexCount-Offset);
    if not Video^.DrawPoly(VERTEX_TRIANGLE_COLOR_NORM,@Vertices[Offset],Count,nil) then
      Exit(False);
    Inc(Offset,Count);
  end;
  Result := True;
end;

procedure TEscalatorRenderer.Draw(Video: PFILTER_PROC_VIDEO;
  const Settings: TEscalatorSettings; Travel: Double; Direction: TTravelDirection;
  CameraAPIAvailable: Boolean);
var
  Output: TOBJECT_IMAGE_PARAM;
  Axis: TVec3;
  Meshes: TEscalatorMeshes;
  Part: TMeshPart;
  HasOutput, CameraDepth: Boolean;
begin
  if not Assigned(Video^.DrawPoly) or not Assigned(Video^.SetImageData) then Exit;
  Video^.SetImageData(@WhitePixel,1,1);
  Output := Default(TOBJECT_IMAGE_PARAM);
  HasOutput := Assigned(Video^.GetOutputImageParam) and
    Video^.GetOutputImageParam(nil,0,@Output,SizeOf(Output));
  if HasOutput and (Output.Alpha <= 0) then Exit;
  UpdateModel(Settings,Travel,Direction);
  if Assigned(Video^.SetDefaultAnchor) then
    Video^.SetDefaultAnchor(FAnchorWidth,FAnchorHeight);

  CameraDepth := (Video^.Object_^.Flag and ObjectFlagCameraTarget) <> 0;
  if CameraAPIAvailable and Assigned(Video^.GetCameraMode) then
    CameraDepth := Video^.GetCameraMode() <> 0;
  CameraDepth := CameraDepth and (not HasOutput or (Output.Alpha >= 1));
  Meshes[mpFixed] := FModel.FixedMesh;
  Meshes[mpMoving] := FMoving;
  Meshes[mpSignal] := FModel.Signals[Direction];
  Meshes[mpLabelLower] := FModel.FloorLabels[ldLower,Direction];
  Meshes[mpLabelUpper] := FModel.FloorLabels[ldUpper,Direction];
  Meshes[mpGlass] := FModel.GlassMesh;

  try
    if Assigned(Video^.SetCullingState) then Video^.SetCullingState(True);
    if Assigned(Video^.SetMaterialShine) then Video^.SetMaterialShine(0.11);
    if CameraDepth then
    begin
      // 不透明な部品で深度を確定してから、半透明の側板を描画する。
      for Part := Low(Meshes) to High(Meshes) do
        if not Submit(Video,Meshes[Part].Vertices,Meshes[Part].Count) then Break;
    end else
    begin
      Axis := Vec(0,0,1);
      if HasOutput then Axis := DepthAxis(Output);
      SortForOutput(Axis,Meshes);
      Submit(Video,FSortedVertices,Length(FSortedVertices));
    end;
  finally
    if Assigned(Video^.SetMaterialShine) then Video^.SetMaterialShine(0);
    if Assigned(Video^.SetCullingState) then Video^.SetCullingState(False);
  end;
end;

end.
