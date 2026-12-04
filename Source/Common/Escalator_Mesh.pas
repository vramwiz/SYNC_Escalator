unit Escalator_Mesh;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 法線付き頂点を組み立てる。モデル座標は X 右、Y 下、Z 上り方向。

interface

uses
  AviUtl2FilterTypes;

type
  TVec3 = record
    X, Y, Z: Single;
  end;

  TMeshBuilder = record
  private
    FVertices: TArray<TVertexColorNorm>;
    FCount: Integer;
  public
    // 頂点バッファの所有権はビルダーにあり、先頭 Count 個が描画対象。
    property Vertices: TArray<TVertexColorNorm> read FVertices;
    property Count: Integer read FCount;
    procedure Clear;
    procedure Triangle(Color: Cardinal; const A, B, C, NA, NB, NC: TVec3;
      Opacity: Single = 1; Emissive: Boolean = False);
    // A → B → C の外積が外向きになる順に、平らな面を追加する。
    procedure Face(Color: Cardinal; const A, B, C, D: TVec3;
      Opacity: Single = 1; Emissive: Boolean = False);
  end;

function Vec(X, Y, Z: Single): TVec3; inline;
function Add(const A, B: TVec3): TVec3; inline;
function Subtract(const A, B: TVec3): TVec3; inline;
function Scale(const V: TVec3; Factor: Single): TVec3; inline;
function Dot(const A, B: TVec3): Single; inline;

procedure TopFace(var Mesh: TMeshBuilder; Color: Cardinal; X0, X1, Z0, Z1, Y: Single);
procedure MeshBeam(var Mesh: TMeshBuilder; Color: Cardinal; X0, X1, Z0, Z1,
  Top0, Top1, Thickness: Single);

implementation

uses
  System.Math;

const
  KeyLight: TVec3 = (X:-0.36; Y:-0.49; Z:-0.794);

function Vec(X, Y, Z: Single): TVec3;
begin
  Result.X := X;
  Result.Y := Y;
  Result.Z := Z;
end;

function Add(const A, B: TVec3): TVec3;
begin
  Result := Vec(A.X+B.X,A.Y+B.Y,A.Z+B.Z);
end;

function Subtract(const A, B: TVec3): TVec3;
begin
  Result := Vec(A.X-B.X,A.Y-B.Y,A.Z-B.Z);
end;

function Scale(const V: TVec3; Factor: Single): TVec3;
begin
  Result := Vec(V.X*Factor,V.Y*Factor,V.Z*Factor);
end;

function Dot(const A, B: TVec3): Single;
begin
  Result := A.X*B.X+A.Y*B.Y+A.Z*B.Z;
end;

function Cross(const A, B: TVec3): TVec3;
begin
  Result := Vec(A.Y*B.Z-A.Z*B.Y,A.Z*B.X-A.X*B.Z,A.X*B.Y-A.Y*B.X);
end;

function DrawVertex(const P, N: TVec3; Color: Cardinal; Opacity: Single; Emissive: Boolean): TVertexColorNorm;
var
  Light: Single;
begin
  Light := Opacity/255;
  if not Emissive then Light := Light*(0.76+0.24*Max(0,Dot(N,KeyLight)));
  Result.X := P.X;
  Result.Y := P.Y;
  Result.Z := P.Z;
  Result.NX := N.X;
  Result.NY := N.Y;
  Result.NZ := N.Z;
  Result.R := ((Color shr 16) and 255)*Light;
  Result.G := ((Color shr 8) and 255)*Light;
  Result.B := (Color and 255)*Light;
  Result.A := Opacity;
end;

procedure TopFace(var Mesh: TMeshBuilder; Color: Cardinal; X0, X1, Z0, Z1, Y: Single);
begin
  Mesh.Face(Color,Vec(X0,Y,Z0),Vec(X1,Y,Z0),Vec(X1,Y,Z1),Vec(X0,Y,Z1));
end;

procedure MeshBeam(var Mesh: TMeshBuilder; Color: Cardinal; X0, X1, Z0, Z1,
  Top0, Top1, Thickness: Single);
begin
  Mesh.Face(Color,Vec(X0,Top0,Z0),Vec(X1,Top0,Z0),Vec(X1,Top1,Z1),Vec(X0,Top1,Z1));
  Mesh.Face(Color,Vec(X0,Top0,Z0),Vec(X0,Top1,Z1),Vec(X0,Top1+Thickness,Z1),Vec(X0,Top0+Thickness,Z0));
  Mesh.Face(Color,Vec(X1,Top0,Z0),Vec(X1,Top0+Thickness,Z0),Vec(X1,Top1+Thickness,Z1),Vec(X1,Top1,Z1));
  Mesh.Face(Color,Vec(X0,Top0+Thickness,Z0),Vec(X0,Top1+Thickness,Z1),
    Vec(X1,Top1+Thickness,Z1),Vec(X1,Top0+Thickness,Z0));
  Mesh.Face(Color,Vec(X0,Top0,Z0),Vec(X0,Top0+Thickness,Z0),Vec(X1,Top0+Thickness,Z0),Vec(X1,Top0,Z0));
  Mesh.Face(Color,Vec(X0,Top1,Z1),Vec(X1,Top1,Z1),Vec(X1,Top1+Thickness,Z1),Vec(X0,Top1+Thickness,Z1));
end;

procedure TMeshBuilder.Clear;
begin
  FCount := 0;
end;

procedure TMeshBuilder.Triangle(Color: Cardinal; const A, B, C, NA, NB, NC: TVec3;
  Opacity: Single; Emissive: Boolean);
begin
  if FCount+3 > Length(FVertices) then
    SetLength(FVertices,Max(768,Length(FVertices)*2));
  // SDK の表面は時計回り。外向き法線は維持したまま B と C を入れ替える。
  FVertices[FCount] := DrawVertex(A,NA,Color,Opacity,Emissive);
  FVertices[FCount+1] := DrawVertex(C,NC,Color,Opacity,Emissive);
  FVertices[FCount+2] := DrawVertex(B,NB,Color,Opacity,Emissive);
  Inc(FCount,3);
end;

procedure TMeshBuilder.Face(Color: Cardinal; const A, B, C, D: TVec3;
  Opacity: Single; Emissive: Boolean);
var
  N: TVec3;
  LengthSquared: Single;
begin
  N := Cross(Subtract(B,A),Subtract(C,A));
  LengthSquared := Dot(N,N);
  if LengthSquared > 1E-10 then
  begin
    N := Scale(N,1/Sqrt(LengthSquared));
    Triangle(Color,A,B,C,N,N,N,Opacity,Emissive);
  end;
  N := Cross(Subtract(C,A),Subtract(D,A));
  LengthSquared := Dot(N,N);
  if LengthSquared > 1E-10 then
  begin
    N := Scale(N,1/Sqrt(LengthSquared));
    Triangle(Color,A,C,D,N,N,N,Opacity,Emissive);
  end;
end;

end.
