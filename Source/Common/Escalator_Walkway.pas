unit Escalator_Walkway;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 窓付きの側壁、平行な動く歩道、歩行者通路を同じフロアに配置する。

interface

uses Escalator_Model, Escalator_World, Escalator_Scene;

// 水平に組み立て済みの Model を基準に、通路の固定メッシュと寸法を World に書く。
// World の既存バッファを再利用する。Model の所有権は呼び出し側にある。
procedure BuildWalkwayWorld(const Settings: TWorldSettings; Model: TEscalatorModel;
  OpenLandings: Boolean; var World: TStationWorld);

implementation

uses System.Math, Escalator_Mesh, Escalator_Settings;

const
  LaneGap = 16.0;
  WallClearance = 65.0;
  SidewalkWidth = 310.0;
  LandingRun = 450.0;
  FloorY = -0.35;

procedure BuildWalkwayWorld(const Settings: TWorldSettings; Model: TEscalatorModel;
  OpenLandings: Boolean; var World: TStationWorld);
var
  Half, LowerPlatform, UpperPlatform, SidewalkLeft: Single;
  Parts: TPartStyles;

  procedure FloorTiles(X0, X1, Z0, Z1: Single);
  const
    TileSize = 62.0;
    Grout = 0.22;
  var
    X, Z, Right, EndZ: Single;
    Col, Row: Integer;
    Base, Tile: Cardinal;
  begin
    Base := Parts[spGround].Color;
    TopFace(World.Mesh,MixColor(Base,0,0.14),X0,X1,Z0,Z1,FloorY);
    Col := 0;
    X := X0;
    while X < X1-Grout do
    begin
      Right := Min(X+TileSize,X1);
      Row := 0;
      Z := Z0;
      while Z < Z1-Grout do
      begin
        EndZ := Min(Z+TileSize,Z1);
        Tile := MixColor(Base,$ECEDEA,0.24+0.04*((3*Col+7*Row) mod 5));
        TopFace(World.Mesh,Tile,X+Grout,Right,Z+Grout,EndZ,FloorY-0.06);
        Z := EndZ;
        Inc(Row);
      end;
      X := Right;
      Inc(Col);
    end;
  end;

  procedure WallFace(Color: Cardinal; X, Top, Bottom, Z0, Z1: Single);
  begin
    World.Mesh.Face(Color,Vec(X,Bottom,Z1),Vec(X,Top,Z1),Vec(X,Top,Z0),Vec(X,Bottom,Z0));
  end;

  procedure WindowWall;
  var
    Z0, Z1, X, Head: Single;
    Base, Frame, Glass: Cardinal;
    I, Bays: Integer;
  begin
    Base := Parts[spSideWall].Color;
    Frame := MixColor(Base,$59636A,0.54);
    Glass := MixColor(Base,$BDDBE5,0.71);
    X := World.LeftX;
    Head := -World.CeilingHeight;
    WallFace(Base,X,Head,FloorY,World.LowerZ,World.UpperZ);
    WallFace(Frame,X+1,-12,FloorY,World.LowerZ,World.UpperZ);
    WallFace(Frame,X+1,-100,-94,World.LowerZ,World.UpperZ);
    Bays := Max(1,Round((World.UpperZ-World.LowerZ)/138));
    for I := 0 to Bays-1 do
    begin
      Z0 := World.LowerZ+(World.UpperZ-World.LowerZ)*I/Bays;
      Z1 := World.LowerZ+(World.UpperZ-World.LowerZ)*(I+1)/Bays;
      WallFace(Frame,X+0.6,Head+24,-100,Z0+5,Z1-5);
      WallFace(Glass,X+1,Head+29,-104,Z0+10,Z1-10);
      WallFace(MixColor(Glass,$FFFFFF,0.29),X+1.2,Head+37,Head+63,Z0+12,Z1-12);
      WallFace(MixColor(Base,Frame,0.18),X+0.4,-94,-12,Z0+3,Z0+3.6);
    end;
  end;

  procedure SidewalkFrontage;
  var
    Bay, Bays: Integer;
    X, Z0, Z1, Head: Single;
    Accent, Pillar, Beam: Cardinal;

    procedure Panel(Color: Cardinal; AtX, Top, Bottom, FromZ, ToZ: Single);
    begin
      World.Mesh.Face(Color,Vec(AtX,Bottom,FromZ),Vec(AtX,Top,FromZ),
        Vec(AtX,Top,ToZ),Vec(AtX,Bottom,ToZ));
    end;

  begin
    // 普通の歩道の外側に、天井までの柱とガラスの出入口を並べる。
    Accent := Parts[spScenery].Color;
    Pillar := MixColor(Accent,$DFE4E4,0.63);
    Beam := MixColor(Accent,$59636A,0.56);
    X := World.RightX;
    Head := -World.CeilingHeight;
    if Parts[spCeiling].Enabled then
      Panel(Beam,X,Head,Head+43,World.LowerZ,World.UpperZ);
    Bays := Max(1,Round((World.UpperZ-World.LowerZ)/325));
    for Bay := 0 to Bays-1 do
    begin
      Z0 := World.LowerZ+(World.UpperZ-World.LowerZ)*Bay/Bays;
      Z1 := World.LowerZ+(World.UpperZ-World.LowerZ)*(Bay+1)/Bays;
      MeshBeam(World.Mesh,Pillar,X-15,X,Z0,Z0+23,Head,Head,FloorY-Head);
      if Odd(Bay) then
      begin
        Panel(Beam,X,Head+43,FloorY,Z0+23,Z1);
        Panel(MixColor(Accent,$A9C8D8,0.73),X-0.7,Head+59,-12,Z0+36,Z1-13);
        Panel(Beam,X-1.1,Head+59,-12,(Z0+Z1)*0.5-2,(Z0+Z1)*0.5+2);
        Panel(MixColor(Accent,$E4DABF,0.55),X-1,Head+91,Head+119,Z0+38,Z1-15);
      end else
        Panel(MixColor(Accent,$D6D8D4,0.76),X,Head+43,FloorY,Z0+23,Z1);
    end;
  end;

  procedure Roof;
  var
    Z, Y: Single;
    Base, Joint: Cardinal;
  begin
    Y := -World.CeilingHeight;
    Base := Parts[spCeiling].Color;
    Joint := MixColor(Base,0,0.13);
    World.Mesh.Face(Base,Vec(World.LeftX,Y,World.UpperZ),Vec(World.RightX,Y,World.UpperZ),
      Vec(World.RightX,Y,World.LowerZ),Vec(World.LeftX,Y,World.LowerZ));
    Z := World.LowerZ+95;
    while Z < World.UpperZ-1 do
    begin
      World.Mesh.Face(Joint,Vec(World.LeftX,Y+0.1,Z+0.65),Vec(World.RightX,Y+0.1,Z+0.65),
        Vec(World.RightX,Y+0.1,Z),Vec(World.LeftX,Y+0.1,Z));
      Z := Z+95;
    end;
  end;

  procedure Lights;
  var
    I, Count: Integer;
    X, Z, Y, HalfLength, Spacing: Single;
    LightColor: Cardinal;
  begin
    Count := EnsureRange(Settings.Lights,0,80);
    if Count = 0 then Exit;
    Spacing := (World.UpperZ-World.LowerZ)/Count;
    HalfLength := Min(52,Spacing*0.30);
    Y := -World.CeilingHeight+1.4;
    LightColor := Parts[spLight].Color;
    for I := 0 to Count-1 do
    begin
      X := -Half*0.42;
      if Odd(I) then X := SidewalkLeft+88;
      Z := World.LowerZ+Spacing*(I+0.46+0.08*((Settings.Seed+I*13) mod 9)/8);
      World.Mesh.Face(LightColor,Vec(X-12,Y,Z+HalfLength),Vec(X+12,Y,Z+HalfLength),
        Vec(X+12,Y,Z-HalfLength),Vec(X-12,Y,Z-HalfLength),1,True);
    end;
  end;

begin
  Parts := Settings.Parts;
  Half := Model.HalfBodyWidth;
  World.Mesh.Clear;
  World.OpenLandings := OpenLandings;
  World.OppositeX := 2*Half+LaneGap;
  World.OppositeForwardSign := 1;
  World.HasOppositeFlight := Parts[spOpposite].Enabled;
  World.ContinuationX := 0;
  World.ContinuationRise := 0;
  World.HasLowerContinuation := False;
  SidewalkLeft := Half;
  if World.HasOppositeFlight then SidewalkLeft := World.OppositeX+Half;
  World.LeftX := -Half-WallClearance;
  World.RightX := World.OppositeX+Half+SidewalkWidth;
  World.LandingLeftX := World.LeftX;
  World.LandingRightX := World.RightX;
  World.LowerZ := Model.LowerComb-LandingRun;
  World.UpperZ := Model.UpperComb+LandingRun;
  World.CeilingHeight := 300;
  if Parts[spGround].Enabled then
  begin
    // 乗降板の外側は一枚の床でつなぎ、走路の間は搬送板に重ならない幅に分ける。
    LowerPlatform := Model.LowerComb-PlatformLength;
    UpperPlatform := Model.UpperComb+PlatformLength;
    FloorTiles(World.LeftX,World.RightX,World.LowerZ,LowerPlatform);
    FloorTiles(World.LeftX,World.RightX,UpperPlatform,World.UpperZ);
    FloorTiles(World.LeftX,-Half,LowerPlatform,UpperPlatform);
    FloorTiles(SidewalkLeft,World.RightX,LowerPlatform,UpperPlatform);
    if World.HasOppositeFlight then
      FloorTiles(Half,World.OppositeX-Half,LowerPlatform,UpperPlatform);
  end;
  if Parts[spSideWall].Enabled then WindowWall;
  if Parts[spScenery].Enabled then SidewalkFrontage;
  if Parts[spCeiling].Enabled then Roof;
  if Parts[spLight].Enabled then Lights;
end;

end.
