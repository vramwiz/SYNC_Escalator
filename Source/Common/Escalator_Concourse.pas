unit Escalator_Concourse;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 改札案内、売店、柱を持つ駅コンコースをポリゴンで組み立てる。

interface

uses Escalator_Mesh, Escalator_Scene;

// ローカル原点は入口中央の床面。+Z がコンコースの奥。
procedure BuildConcourse(var Mesh: TMeshBuilder; const Settings: TWorldSettings;
  CeilingHeight, EntryHalfWidth: Single);

implementation

uses System.Math, Escalator_Settings, Escalator_Details;

const
  RoomHalfWidth = 365.0;
  RoomLength = 735.0;
  SignDark = $30363D;
  Metal = $494A4D;
  Amber = $FAD34D;

procedure BuildConcourse(var Mesh: TMeshBuilder; const Settings: TWorldSettings;
  CeilingHeight, EntryHalfWidth: Single);
var
  Tint: Cardinal;
  Lettering: TFloorText;

  function Ink(Color: Cardinal): Cardinal;
  begin
    Result := TintColor(Color,Tint);
  end;

  procedure Block(Color: Cardinal; X0, X1, Y0, Y1, Z0, Z1: Single);
  begin
    MeshBeam(Mesh,Ink(Color),X0,X1,Z0,Z1,Y0,Y0,Y1-Y0);
  end;

  procedure Front(Color: Cardinal; X0, X1, Y0, Y1, Z: Single; Lit: Boolean = False);
  begin
    Mesh.Face(Ink(Color),Vec(X0,Y1,Z),Vec(X1,Y1,Z),Vec(X1,Y0,Z),Vec(X0,Y0,Z),1,Lit);
  end;

  procedure Letters(const Text: string; Color: Cardinal; X, Y, Z, W, H: Single);
  begin
    Lettering.AddToSign(Mesh,Text,Ink(Color),X,Y,Z,W,H);
  end;

  procedure Floor;
  const
    TileWidth = 56;
    TileDepth = 56;
  var
    Col, Row: Integer;
    X0, X1, Z0, Z1, Glow: Single;
    Base, Tile: Cardinal;
  begin
    Base := MixColor(Settings.Parts[spGround].Color,$D8D2CC,0.62);
    if Settings.Parts[spScenery].Enabled then
    begin
      // 誘導ブロックの列を入口付近の床に敷く。
      TopFace(Mesh,Ink(Amber),-RoomHalfWidth,RoomHalfWidth,62,77,-0.30);
      for Col := -45 to 45 do
        for Row := 0 to 1 do
        begin
          X0 := 8*Col;
          Z0 := 65+Row*6;
          TopFace(Mesh,Ink($FFE79B),X0-1.45,X0+1.45,Z0,Z0+2.8,-0.44);
        end;
    end;
    for Col := -6 to 6 do
      for Row := 0 to 13 do
      begin
        X0 := Max(-RoomHalfWidth,Col*TileWidth-TileWidth*0.5+0.65);
        X1 := Min(RoomHalfWidth,Col*TileWidth+TileWidth*0.5-0.65);
        Z0 := Row*TileDepth+0.65;
        Z1 := Min(RoomLength,(Row+1)*TileDepth-0.65);
        Glow := 0.06*((Col*3+Row*5+100) mod 4);
        if Settings.Parts[spLight].Enabled then
          Glow := Glow+0.17*Max(0,1-Abs(Abs(Col)-2)*0.6);
        Tile := MixColor(Base,$FFF3DE,Glow);
        TopFace(Mesh,Ink(Tile),X0,X1,Z0,Z1,-0.05);
      end;
    TopFace(Mesh,Ink(MixColor(Base,$696E77,0.42)),-RoomHalfWidth,RoomHalfWidth,0,RoomLength,0);
  end;

  procedure Ceiling;
  var
    X, Z, Y: Single;
    Col, Row, Side, Count: Integer;
    Base, Lamp: Cardinal;
  begin
    Y := -CeilingHeight;
    Base := MixColor(Settings.Parts[spCeiling].Color,$E9E4DB,0.60);
    if Settings.Parts[spLight].Enabled then
    begin
      Count := Min(6,Settings.Lights);
      Lamp := MixColor(Settings.Parts[spLight].Color,$FFFFFF,0.30);
      for Row := 1 to Count do
        for Side := -1 to 1 do
        begin
          if Side = 0 then Continue;
          X := Side*110;
          Z := 60+Row*99;
          Block(MixColor(Base,$716252,0.35),X-64,X+64,Y,Y+4,Z-13,Z+13);
          Mesh.Face(Ink(Lamp),Vec(X-61,Y+4.2,Z-11),Vec(X-61,Y+4.2,Z+11),
            Vec(X+61,Y+4.2,Z+11),Vec(X+61,Y+4.2,Z-11),1,True);
        end;
    end;
    if not Settings.Parts[spCeiling].Enabled then Exit;
    for Col := -3 to 3 do
      for Row := 0 to 7 do
      begin
        X := Col*105;
        Z := Row*92;
        Mesh.Face(Ink(MixColor(Base,$FFF5E7,0.07*((Col+Row+7) mod 3))),
          Vec(X-52,Y+0.08,Z+0.6),Vec(X-52,Y+0.08,Z+91.4),
          Vec(X+52,Y+0.08,Z+91.4),Vec(X+52,Y+0.08,Z+0.6));
      end;
    Mesh.Face(Ink(MixColor(Base,$7C7773,0.34)),
      Vec(-RoomHalfWidth,Y,0),Vec(-RoomHalfWidth,Y,RoomLength),
      Vec(RoomHalfWidth,Y,RoomLength),Vec(RoomHalfWidth,Y,0));
  end;

  procedure SideTiles(Side: Integer);
  var
    Row, Col: Integer;
    Z0, Z1, Y0, Y1: Single;
    Base: Cardinal;

    function WidthAt(Z: Single): Single;
    begin
      Result := EntryHalfWidth+(RoomHalfWidth-EntryHalfWidth)*Min(1,Z/135);
    end;

    procedure Tile(Color: Cardinal; A, B, Bottom, Top, Inset: Single);
    var
      NearX, FarX: Single;
    begin
      NearX := Side*(WidthAt(A)-Inset);
      FarX := Side*(WidthAt(B)-Inset);
      if Side < 0 then
        Mesh.Face(Ink(Color),Vec(NearX,Bottom,A),Vec(FarX,Bottom,B),
          Vec(FarX,Top,B),Vec(NearX,Top,A))
      else
        Mesh.Face(Ink(Color),Vec(FarX,Bottom,B),Vec(NearX,Bottom,A),
          Vec(NearX,Top,A),Vec(FarX,Top,B));
    end;

  begin
    Base := MixColor(Settings.Parts[spSideWall].Color,$DFBA93,0.54);
    for Col := -3 to 9 do
    begin
      if Col < 0 then
      begin
        Z0 := 135+Col*45;
        Z1 := Z0+45;
      end else
      begin
        Z0 := 135+Col*60;
        Z1 := Z0+60;
      end;
      for Row := 0 to 6 do
      begin
        Y0 := -10-Row*(CeilingHeight-10)/7;
        Y1 := -10-(Row+1)*(CeilingHeight-10)/7;
        Tile(MixColor(Base,$FAE9D6,0.07*((Row+2*(Col+4)) mod 4)),Z0+0.55,Z1-0.55,
          Y0-0.5,Y1+0.5,0.2);
      end;
    end;
    // 開口の幅からコンコース本体の幅へ広げ、手前の壁と隙間なくつなぐ。
    Tile(MixColor(Base,$766353,0.45),0,135,1,-CeilingHeight,0);
    Tile(MixColor(Base,$766353,0.45),135,RoomLength,1,-CeilingHeight,0);
    // 巾木を踏面よりわずかに下まで通し、投影後も床との継ぎ目を閉じる。
    Tile($736259,0,135,1,-10,0.4);
    Tile($736259,135,RoomLength,1,-10,0.4);
  end;

  procedure Cylinder(Base: Cardinal; X, Z, Top, Bottom, RadiusTop, RadiusBottom: Single;
    Steel: Boolean);
  const
    Sides = 18;
  var
    I: Integer;
    StartAngle, EndAngle: Single;
    Color: Cardinal;
  begin
    for I := 0 to Sides-1 do
    begin
      StartAngle := 2*Pi*I/Sides;
      EndAngle := 2*Pi*(I+1)/Sides;
      Color := Base;
      if Steel then
        Color := MixColor(Base,$FFF1DC,0.56*Power(Abs(Sin(StartAngle+0.49)),5));
      Mesh.Face(Ink(Color),Vec(X+RadiusTop*Cos(StartAngle),Top,Z+RadiusTop*Sin(StartAngle)),
        Vec(X+RadiusBottom*Cos(StartAngle),Bottom,Z+RadiusBottom*Sin(StartAngle)),
        Vec(X+RadiusBottom*Cos(EndAngle),Bottom,Z+RadiusBottom*Sin(EndAngle)),
        Vec(X+RadiusTop*Cos(EndAngle),Top,Z+RadiusTop*Sin(EndAngle)));
    end;
  end;

  procedure Plant(X,Z: Single);
  var
    I: Integer;
    Angle, Radius, Y: Single;
    Color: Cardinal;
    Base, Tip, A, B: TVec3;
  begin
    Cylinder($AB8965,X,Z,-28,0,15,10,False);
    Cylinder($D9B17F,X,Z,-32,-26,16,16,False);
    Block($675938,X-1.4,X+1.4,-81,-30,Z-1.4,Z+1.4);
    for I := 0 to 19 do
    begin
      Angle := I*2.39996;
      Radius := 13+(I mod 5)*4;
      Y := -48-(I mod 7)*7;
      Color := MixColor($658047,$AFBD59,(I mod 4)*0.22);
      Base := Vec(X,Y+8,Z);
      Tip := Vec(X+Radius*Cos(Angle),Y-7,Z+Radius*Sin(Angle));
      A := Vec(X+0.57*Radius*Cos(Angle)-5*Sin(Angle),Y-4,Z+0.57*Radius*Sin(Angle)+5*Cos(Angle));
      B := Vec(X+0.59*Radius*Cos(Angle)+5*Sin(Angle),Y+2,Z+0.59*Radius*Sin(Angle)-5*Cos(Angle));
      Mesh.Face(Ink(Color),Base,A,Tip,B);
      Mesh.Face(Ink(Color),Base,B,Tip,A);
    end;
  end;

  procedure DirectionsSign;
  const
    Z = 157.0;
    Y = -245.0;
  var
    Color: Cardinal;
  begin
    Block(Metal,-105,-100,-CeilingHeight,Y-23,Z+6,Z+11);
    Block(Metal,100,105,-CeilingHeight,Y-23,Z+6,Z+11);
    Block($65605B,-149,149,Y-24,Y+24,Z,Z+9);
    Front(SignDark,-146,146,Y-21.5,Y+21.5,Z-0.12);
    Front($858681,33,34,Y-18,Y+18,Z-0.35);
    Front(Amber,52,106,Y-15,Y+15,Z-0.35,True);
    Front(Amber,-130,-123,Y-8,Y+13,Z-0.36,True);
    Color := Ink(Amber);
    Mesh.Triangle(Color,Vec(-139,Y-4,Z-0.36),Vec(-114,Y-4,Z-0.36),Vec(-126.5,Y-17,Z-0.36),
      Vec(0,0,-1),Vec(0,0,-1),Vec(0,0,-1),1,True);
    Letters('改札口',$FFF8EF,-28,Y-6,Z-0.40,103,15.5);
    Letters('Ticket Gate',$F6ECE1,-28,Y+10,Z-0.40,102,7.0);
    Letters('出口',$3A3632,79,Y-5,Z-0.45,44,12);
    Letters('Exit',$3A3632,79,Y+8,Z-0.45,32,6);
    Front($FFF7E6,115,132,Y-2.5,Y+2.5,Z-0.38,True);
    Color := Ink($FFF7E6);
    Mesh.Triangle(Color,Vec(129,Y+9,Z-0.38),Vec(141,Y,Z-0.38),Vec(129,Y-9,Z-0.38),
      Vec(0,0,-1),Vec(0,0,-1),Vec(0,0,-1),1,True);
  end;

  procedure Shop(X0, X1, Z: Single; const Name: string; Header, Interior: Cardinal);
  var
    Bay, Shelf: Integer;
    A, B, X, Y: Single;
    ShelfColor: Cardinal;
  begin
    Block($A59482,X0,X1,-CeilingHeight,0,Z+43,Z+77);
    Block(Metal,X0,X1,-235,-199,Z-5,Z+40);
    Front(Header,X0+5,X1-5,-231,-202,Z-5.2,True);
    Letters(Name,$FFF6DE,(X0+X1)/2,-216,Z-5.4,X1-X0-27,15);
    Block(Interior,X0+4,X1-4,-198,-56,Z+36,Z+44);
    for Bay := 0 to 2 do
    begin
      A := X0+(X1-X0)*Bay/3;
      B := X0+(X1-X0)*(Bay+1)/3;
      Block(Metal,A,A+4,-204,-52,Z-4,Z+2);
      for Shelf := 0 to 2 do
      begin
        Y := -176+Shelf*37;
        Block(MixColor(Interior,$6C5951,0.37),A+8,B-6,Y,Y+2,Z+21,Z+32);
        X := A+9+(Shelf mod 2)*6;
        while X+8 < B-5 do
        begin
          ShelfColor := MixColor($E7CEA1,$759092,0.13*((Round(X)+Shelf+400) mod 7));
          Block(ShelfColor,X,X+5,Y-12,Y,Z+23,Z+29);
          X := X+10;
        end;
      end;
    end;
    Block(Metal,X1-4,X1,-204,-52,Z-4,Z+2);
    Block($BDAF9F,X0,X1,-55,0,Z-9,Z+44);
    Block($EEE0CD,X0-1,X1+1,-58,-53,Z-10,Z+44);
  end;

  procedure PassageBeyondGates;
  var
    Z, Y: Single;
    Row: Integer;
    FloorColor, CeilingColor, WallColor: Cardinal;
  begin
    Y := -CeilingHeight;
    FloorColor := MixColor(Settings.Parts[spGround].Color,$DBD7CA,0.48);
    CeilingColor := MixColor(Settings.Parts[spCeiling].Color,$D0C9C0,0.52);
    WallColor := MixColor(Settings.Parts[spSideWall].Color,$A8A5A0,0.55);
    for Row := 0 to 6 do
    begin
      Z := RoomLength+Row*68;
      if Settings.Parts[spGround].Enabled then
      begin
        TopFace(Mesh,Ink(FloorColor),44,196,Z,Z+67.1,0);
        TopFace(Mesh,Ink(MixColor(FloorColor,$665E58,0.34)),44,196,Z+67.1,Z+68,0);
      end;
      if Settings.Parts[spCeiling].Enabled then
        Mesh.Face(Ink(CeilingColor),Vec(44,Y,Z),Vec(44,Y,Z+68),Vec(196,Y,Z+68),Vec(196,Y,Z));
      if Settings.Parts[spSideWall].Enabled then
      begin
        Mesh.Face(Ink(WallColor),Vec(44,0,Z),Vec(44,0,Z+68),Vec(44,Y,Z+68),Vec(44,Y,Z));
        Mesh.Face(Ink(WallColor),Vec(196,0,Z+68),Vec(196,0,Z),Vec(196,Y,Z),Vec(196,Y,Z+68));
      end;
      if Settings.Parts[spLight].Enabled and (Row < Settings.Lights) then
        Mesh.Face(Ink(Settings.Parts[spLight].Color),Vec(83,Y+2,Z+22),Vec(83,Y+2,Z+37),
          Vec(157,Y+2,Z+37),Vec(157,Y+2,Z+22),1,True);
    end;
  end;

  procedure Gates;
  var
    I: Integer;
    X, Z: Single;
  begin
    Z := 638;
    for I := 0 to 2 do
    begin
      X := 60+I*39;
      Block($7F8D91,X-6,X+6,-88,0,Z,Z+77);
      Block($343C44,X-6.5,X+6.5,-90,-80,Z,Z+77);
      Front($60BDA1,X-4,X+4,-70,-61,Z-0.2,True);
    end;
  end;

begin
  Mesh.Clear;
  Tint := Settings.Parts[spDistant].Color;
  if Settings.Parts[spScenery].Enabled then
  begin
    DirectionsSign;
    Cylinder($9B9491,-161,311,-CeilingHeight,0,27,27,True);
    Cylinder($77747B,-161,311,-12,0,28.5,28.5,True);
    Cylinder($AAA39A,252,472,-CeilingHeight,0,22,22,True);
    Cylinder($817971,252,472,-10,0,23,23,True);
    Shop(-359,-190,389,'駅ナカショップ',$B08554,$F3C288);
    Shop(194,359,282,'駅ナカショップ',$A4734D,$F4CB92);
    Shop(-181,40,555,'きっぷうりば',$60859D,$C9D8DF);
    Plant(-232,359);
    Plant(161,521);
    Gates;
  end;
  if Settings.Parts[spGround].Enabled then Floor;
  Ceiling;
  PassageBeyondGates;
  if Settings.Parts[spSideWall].Enabled then
  begin
    SideTiles(-1);
    SideTiles(1);
  end;
end;

end.
