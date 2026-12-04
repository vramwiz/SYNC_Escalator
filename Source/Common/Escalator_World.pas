unit Escalator_World;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 駅・地下通路の固定メッシュ。寸法はエスカレーターの乗降口から求める。

interface

uses Escalator_Model, Escalator_Mesh, Escalator_Scene;

type
  TStationWorld = record
    Mesh: TMeshBuilder;
    LeftX, RightX, LandingLeftX, LandingRightX: Single;
    LowerZ, UpperZ, OppositeX, CeilingHeight: Single;
    OppositeForwardSign: Integer; // 1 は平行、-1 は水平に180度回した走路。
    ContinuationX, ContinuationRise: Single; // 上下への増設走路。高低差 0 は増設なし。
    OpenLandings, HasOppositeFlight, HasLowerContinuation: Boolean;
  end;

procedure BuildWorld(const Settings: TWorldSettings; Model: TEscalatorModel;
  OpenLandings: Boolean; var World: TStationWorld);

implementation

uses System.Math, Escalator_Settings;

const
  PassageLength = 590.0; // 降車後の視点から駅の背景が見える位置に開口を設ける。
  LandingWallRun = 90.0; // 乗降口から側壁を 90 cm 延ばして開放フロアにつなぐ。
  LandingExtension = 145.0; // 開放したフロアの左右に広げる幅。
  LandingLift = 0.35; // 本体の乗降口と同じ床高さに接続する。
  StairWidth = 122.0;
  LaneGap = 9.0;

function Random01(Seed, Index, Channel: Integer): Single;
var
  Hash: UInt64;
begin
  // フレーム時刻に依存せず、追加した照明やタイルの位置を再現する。
  Hash := (UInt64(Seed)+UInt64(Index)*374761393+UInt64(Channel)*668265263) and $FFFFFFFF;
  Hash := ((Hash xor (Hash shr 13))*1274126177) and $FFFFFFFF;
  Result := ((Hash xor (Hash shr 16)) and $FFFFFF)/16777215;
end;

procedure BuildWorld(const Settings: TWorldSettings; Model: TEscalatorModel;
  OpenLandings: Boolean; var World: TStationWorld);
var
  Half, StairLeft, StairRight, LowY, HighY, LowZ, HighZ: Single;
  Opposite: Boolean;
  Swatches: TPartStyles;

  procedure FloorTiles(X0, X1, Z0, Z1, Y: Single);
  var
    Col, Row: Integer;
    A, B, C, D, Near_, Far_, Left_, Right_: Single;
    Base, Tile, Grout: Cardinal;
  begin
    if (X1 <= X0) or (Z1 <= Z0) then Exit;
    Base := Swatches[spGround].Color;
    Grout := MixColor(Base,$665E59,0.25);
    for Row := Floor(Z0/64) to Ceil(Z1/64)-1 do
    begin
      Near_ := Max(Z0,Row*64);
      Far_ := Min(Z1,(Row+1)*64);
      C := EnsureRange(Row*64+0.58,Near_,Far_);
      D := EnsureRange((Row+1)*64-0.58,Near_,Far_);
      TopFace(World.Mesh,Grout,X0,X1,Near_,C,Y);
      TopFace(World.Mesh,Grout,X0,X1,D,Far_,Y);
      for Col := Floor(X0/66) to Ceil(X1/66)-1 do
      begin
        Left_ := Max(X0,Col*66);
        Right_ := Min(X1,(Col+1)*66);
        A := EnsureRange(Col*66+0.58,Left_,Right_);
        B := EnsureRange((Col+1)*66-0.58,Left_,Right_);
        Tile := MixColor(Base,$E5D9CD,0.03+0.13*Random01(Settings.Seed,
          (Row+100)*23+Col+20,1));
        TopFace(World.Mesh,Grout,Left_,A,C,D,Y);
        TopFace(World.Mesh,Tile,A,B,C,D,Y);
        TopFace(World.Mesh,Grout,B,Right_,C,D,Y);
      end;
    end;
  end;

  procedure Landing(Z0, Z1, Y: Single; Upper: Boolean);
  var
    A, B: Single;
  begin
    A := Z0;
    B := Z0+PlatformLength;
    if not Upper then
    begin
      A := Z1-PlatformLength;
      B := Z1;
    end;
    if Upper then FloorTiles(World.LandingLeftX,World.LandingRightX,B,Z1,Y)
    else FloorTiles(World.LandingLeftX,World.LandingRightX,Z0,A,Y);
    FloorTiles(World.LandingLeftX,-Half,A,B,Y);
    if Opposite then
    begin
      FloorTiles(Half,World.OppositeX-Half,A,B,Y);
      FloorTiles(World.OppositeX+Half,World.LandingRightX,A,B,Y);
    end else
      FloorTiles(Half,World.LandingRightX,A,B,Y);
  end;

  procedure UseStairs;
  var
    I, Count: Integer;
    StartZ, EndZ, Z0, Z1, Y, Previous, Rail0, Rail1, RailX, X: Single;
    Base, Nosing, Riser: Cardinal;
  begin
    // 両端は乗降口と同じ床面。途中の段は同じ高さ・奥行きにする。
    StartZ := Model.LowerGrade;
    EndZ := Model.UpperGrade;
    Count := Max(1,Ceil((LowY-HighY)/17));
    FloorTiles(StairLeft,StairRight,LowZ,StartZ,LowY);
    FloorTiles(StairLeft,StairRight,EndZ,HighZ,HighY);
    Base := Swatches[spStairs].Color;
    Nosing := MixColor(Base,$EDE0C8,0.60);
    Riser := MixColor(Base,$33313A,0.22);
    Previous := LowY;
    for I := 0 to Count-1 do
    begin
      Z0 := StartZ+(EndZ-StartZ)*I/Count;
      Z1 := StartZ+(EndZ-StartZ)*(I+1)/Count;
      Y := LowY+(HighY-LowY)*(I+1)/Count;
      World.Mesh.Face(Riser,Vec(StairLeft,Y,Z0),Vec(StairLeft,Previous,Z0),
        Vec(StairRight,Previous,Z0),Vec(StairRight,Y,Z0));
      TopFace(World.Mesh,Nosing,StairLeft,StairRight,Z0,Z0+2.7,Y);
      TopFace(World.Mesh,Base,StairLeft,StairRight,Z0+2.7,Z1,Y);
      Previous := Y;
    end;
    if Swatches[spRail].Enabled then
    begin
      X := StairLeft+7;
      RailX := X+4.5;
      Rail0 := LowY-79;
      Rail1 := HighY-79;
      MeshBeam(World.Mesh,Swatches[spRail].Color,X,RailX,StartZ,EndZ,Rail0,Rail1,4.5);
      MeshBeam(World.Mesh,Swatches[spRail].Color,X,RailX,StartZ-24,StartZ,Rail0,Rail0,4.5);
      MeshBeam(World.Mesh,Swatches[spRail].Color,X,RailX,EndZ,EndZ+24,Rail1,Rail1,4.5);
      for I := 0 to Count-1 do
        if (I mod 4 = 0) or (I = Count-1) then
        begin
          Z0 := StartZ+(EndZ-StartZ)*(I+0.5)/Count;
          Y := LowY+(HighY-LowY)*(I+1)/Count;
          MeshBeam(World.Mesh,Swatches[spRail].Color,X+1,RailX-1,Z0-1.8,Z0+1.8,
            Rail0+(Rail1-Rail0)*(I+0.5)/Count,Rail0+(Rail1-Rail0)*(I+0.5)/Count,Y-
            (Rail0+(Rail1-Rail0)*(I+0.5)/Count));
        end;
    end;
  end;

  procedure LandingWallReturn(X0, X1, Y, Z: Single);
  var
    Col, Row, Columns: Integer;
    Left, Right, InnerLeft, InnerRight, Low, High, TileBottom, TileTop: Single;
    Wall, Grout, Tile: Cardinal;

    procedure Plate(Color: Cardinal; A, B, Bottom, Top: Single);
    var
      P0, P1, P2, P3: TVec3;
    begin
      P0 := Vec(A,Y-Bottom,Z);
      P1 := Vec(B,Y-Bottom,Z);
      P2 := Vec(B,Y-Top,Z);
      P3 := Vec(A,Y-Top,Z);
      World.Mesh.Face(Color,P0,P1,P2,P3);
      World.Mesh.Face(Color,P3,P2,P1,P0);
    end;

  begin
    Wall := Swatches[spSideWall].Color;
    Grout := MixColor(Wall,$795E56,0.29);
    Columns := Ceil((X1-X0)/56);
    for Col := 0 to Columns-1 do
    begin
      Left := X0+(X1-X0)*Col/Columns;
      Right := X0+(X1-X0)*(Col+1)/Columns;
      InnerLeft := Left+0.62;
      InnerRight := Right-0.62;
      Plate(Grout,Left,InnerLeft,0,World.CeilingHeight);
      Plate(Grout,InnerRight,Right,0,World.CeilingHeight);
      for Row := 0 to 5 do
      begin
        Low := Max(0,-26+Row*(World.CeilingHeight+26)/6);
        High := -26+(Row+1)*(World.CeilingHeight+26)/6;
        TileBottom := Low;
        TileTop := High;
        if Row > 0 then TileBottom := Low+0.57;
        if Row < 5 then TileTop := High-0.57;
        if Row > 0 then Plate(Grout,InnerLeft,InnerRight,Low-0.57,TileBottom);
        Tile := MixColor(Wall,$F7EEE1,0.08+0.15*Random01(Settings.Seed,Col*6+Row,3));
        if Row = 0 then Tile := MixColor(Tile,$645850,0.35);
        Plate(Tile,InnerLeft,InnerRight,TileBottom,TileTop);
      end;
    end;
  end;

  procedure WallsAndCeiling;
  var
    I, Segments, Section, Row, Side: Integer;
    Cuts: array[0..5] of Single;
    LeftBound, RightBound: Single;
    Z0, Z1, Y0, Y1, X, A, B, AY, BY, Height, NextHeight, Bottom, Top: Single;
    Wall, Tile, Trim, Ceiling, Grout: Cardinal;

    procedure WallBand(Color: Cardinal; A, B, Floor0, Floor1, Bottom, Top, SideX: Single);
    begin
      if Side < 0 then
        World.Mesh.Face(Color,Vec(SideX,Floor0-Bottom,A),Vec(SideX,Floor1-Bottom,B),
          Vec(SideX,Floor1-Top,B),Vec(SideX,Floor0-Top,A))
      else
        World.Mesh.Face(Color,Vec(SideX,Floor1-Bottom,B),Vec(SideX,Floor0-Bottom,A),
          Vec(SideX,Floor0-Top,A),Vec(SideX,Floor1-Top,B));
    end;

  begin
    Cuts[0] := World.LowerZ;
    Cuts[1] := LowZ;
    Cuts[2] := Model.LowerGrade;
    Cuts[3] := Model.UpperGrade;
    Cuts[4] := HighZ;
    Cuts[5] := World.UpperZ;
    if OpenLandings then
    begin
      Cuts[1] := LowZ-LandingWallRun;
      Cuts[4] := HighZ+LandingWallRun;
    end;
    Wall := Swatches[spSideWall].Color;
    Ceiling := Swatches[spCeiling].Color;
    Trim := Swatches[spScenery].Color;
    Grout := MixColor(Wall,$795E56,0.29);
    for Section := 0 to High(Cuts)-1 do
    begin
      LeftBound := World.LeftX;
      RightBound := World.RightX;
      if OpenLandings and ((Section = 0) or (Section = High(Cuts)-1)) then
      begin
        LeftBound := World.LandingLeftX;
        RightBound := World.LandingRightX;
      end;
      Segments := Ceil((Cuts[Section+1]-Cuts[Section])/56);
      for I := 0 to Segments-1 do
      begin
        Z0 := Cuts[Section]+(Cuts[Section+1]-Cuts[Section])*I/Segments;
        Z1 := Cuts[Section]+(Cuts[Section+1]-Cuts[Section])*(I+1)/Segments;
        Y0 := Model.DeckY(Z0)-LandingLift;
        Y1 := Model.DeckY(Z1)-LandingLift;
        if Swatches[spCeiling].Enabled then
          World.Mesh.Face(MixColor(Ceiling,$F6EFE4,0.05*(I mod 5)),
            Vec(LeftBound,Y0-World.CeilingHeight,Z0),Vec(LeftBound,Y1-World.CeilingHeight,Z1),
            Vec(RightBound,Y1-World.CeilingHeight,Z1),Vec(RightBound,Y0-World.CeilingHeight,Z0));
        for Side := -1 to 1 do
        begin
          if Side = 0 then Continue;
          X := LeftBound;
          if Side > 0 then X := RightBound;
          if Swatches[spSideWall].Enabled then
          begin
            A := Z0+0.62;
            B := Z1-0.62;
            AY := Y0+(Y1-Y0)*0.62/(Z1-Z0);
            BY := Y1-(Y1-Y0)*0.62/(Z1-Z0);
            WallBand(Grout,Z0,A,Y0,AY,-26,World.CeilingHeight,X);
            WallBand(Grout,B,Z1,BY,Y1,-26,World.CeilingHeight,X);
            Bottom := -26;
            for Row := 0 to 5 do
            begin
              Height := -26+Row*(World.CeilingHeight+26)/6;
              NextHeight := -26+(Row+1)*(World.CeilingHeight+26)/6;
              if Row > 0 then
              begin
                Bottom := Height+0.57;
                WallBand(Grout,A,B,AY,BY,Height-0.57,Bottom,X);
              end;
              Top := NextHeight;
              if Row < 5 then Top := Top-0.57;
              Tile := MixColor(Wall,$F7EEE1,0.08+0.15*Random01(Settings.Seed,
                Section*900+I*12+Row*2+(Side+1) div 2,2));
              if Row = 0 then Tile := MixColor(Tile,$645850,0.35);
              WallBand(Tile,A,B,AY,BY,Bottom,Top,X);
            end;
          end;
          if Swatches[spScenery].Enabled then
          begin
            WallBand(Trim,Z0,Z1,Y0,Y1,0,10,X-Side*0.24);
            WallBand(MixColor(Trim,$D2B499,0.35),Z0,Z1,Y0,Y1,210,216,X-Side*0.24);
          end;
        end;
      end;
    end;
    if OpenLandings and Swatches[spSideWall].Enabled then
    begin
      // 乗降口側の壁を折り返し、広いフロアの壁につなぐ。中央は通路として開ける。
      LandingWallReturn(World.LandingLeftX,World.LeftX,LowY,Cuts[1]);
      LandingWallReturn(World.RightX,World.LandingRightX,LowY,Cuts[1]);
      LandingWallReturn(World.LandingLeftX,World.LeftX,HighY,Cuts[4]);
      LandingWallReturn(World.RightX,World.LandingRightX,HighY,Cuts[4]);
    end;
  end;

  procedure Lighting;
  var
    I: Integer;
    Z, Offset, X, Y0, Y1, HalfLength, HalfWidth: Single;
    Fixture, Diffuser: Cardinal;
  begin
    Fixture := MixColor(Swatches[spLight].Color,$514E51,0.72);
    Diffuser := Swatches[spLight].Color;
    for I := 0 to Settings.Lights-1 do
    begin
      Offset := 0.5+(Random01(Settings.Seed,I,3)-0.5)*0.42;
      Z := World.LowerZ+(World.UpperZ-World.LowerZ)*(I+Offset)/Settings.Lights;
      X := 4+(Random01(Settings.Seed,I,4)-0.5)*15;
      HalfLength := Min(19,(World.UpperZ-World.LowerZ)/Settings.Lights*0.22);
      HalfWidth := Min(0.31*(World.RightX-World.LeftX),112);
      Y0 := Model.DeckY(Z-HalfLength)-World.CeilingHeight+1.5;
      Y1 := Model.DeckY(Z+HalfLength)-World.CeilingHeight+1.5;
      MeshBeam(World.Mesh,Fixture,X-HalfWidth,X+HalfWidth,Z-HalfLength,Z+HalfLength,Y0,Y1,5);
      MeshBeam(World.Mesh,Diffuser,X-HalfWidth+4,X+HalfWidth-4,Z-HalfLength+3,
        Z+HalfLength-3,Y0+4.8,Y1+4.8,1.4);
    end;
  end;

  procedure PortalTrim(Z, Y: Single);
  var
    Frame: Cardinal;
  begin
    Frame := TintColor($C3BEB5,Swatches[spDistant].Color);
    if Swatches[spSideWall].Enabled then
    begin
      MeshBeam(World.Mesh,Frame,World.LeftX,World.LeftX+7,Z-5,Z+5,Y-World.CeilingHeight,
        Y-World.CeilingHeight,World.CeilingHeight);
      MeshBeam(World.Mesh,Frame,World.RightX-7,World.RightX,Z-5,Z+5,Y-World.CeilingHeight,
        Y-World.CeilingHeight,World.CeilingHeight);
    end;
    if Swatches[spCeiling].Enabled then
      MeshBeam(World.Mesh,Frame,World.LeftX,World.RightX,Z-5,Z+5,Y-World.CeilingHeight,
        Y-World.CeilingHeight,7);
  end;

begin
  World.Mesh.Clear;
  Swatches := Settings.Parts;
  Half := Model.HalfBodyWidth;
  StairRight := -Half-LaneGap;
  StairLeft := StairRight-StairWidth;
  World.LeftX := StairLeft-5;
  World.OppositeX := 2*Half+LaneGap;
  World.OppositeForwardSign := 1;
  World.ContinuationRise := 0;
  World.HasLowerContinuation := False;
  World.RightX := World.OppositeX+Half+15;
  World.CeilingHeight := 320;
  LowZ := Model.LowerComb;
  HighZ := Model.UpperComb;
  LowY := Model.DeckY(LowZ)-LandingLift;
  HighY := Model.DeckY(HighZ)-LandingLift;
  World.LowerZ := LowZ-PassageLength;
  World.UpperZ := HighZ+PassageLength;
  World.OpenLandings := OpenLandings;
  World.LandingLeftX := World.LeftX;
  World.LandingRightX := World.RightX;
  if OpenLandings then
  begin
    World.LandingLeftX := World.LandingLeftX-LandingExtension;
    World.LandingRightX := World.LandingRightX+LandingExtension;
  end;
  Opposite := Swatches[spOpposite].Enabled;
  World.HasOppositeFlight := Opposite;
  // 種類ごとに施設を追加できるよう、本体とは別に周辺空間を組み立てる。
  case Settings.Kind of
    skStation:
    begin
      if Swatches[spGround].Enabled then
      begin
        Landing(World.LowerZ,LowZ,LowY,False);
        Landing(HighZ,World.UpperZ,HighY,True);
      end;
      if Swatches[spStairs].Enabled then UseStairs;
      if Swatches[spFoundation].Enabled then
      begin
        MeshBeam(World.Mesh,Swatches[spFoundation].Color,StairRight,-Half,LowZ,HighZ,LowY+30,HighY+30,16);
        if Opposite then
          MeshBeam(World.Mesh,Swatches[spFoundation].Color,Half,World.OppositeX-Half,
            LowZ,HighZ,LowY+30,HighY+30,16);
      end;
      WallsAndCeiling;
      if Swatches[spLight].Enabled then Lighting;
      if Swatches[spDistant].Enabled and not OpenLandings then
      begin
        PortalTrim(World.LowerZ+5,LowY);
        PortalTrim(World.UpperZ-5,HighY);
      end;
    end;
  end;
end;

end.
