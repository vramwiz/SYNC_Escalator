unit Escalator_Airport;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 空港ロビーの柱、案内板、待合席と出発フロアの3D形状。

interface

uses Escalator_Mesh, Escalator_Scene;

procedure AddAirportLobby(var Mesh: TMeshBuilder; const Settings: TWorldSettings;
  FloorY, RoofY, LowerComb, UpperComb: Single);

procedure BuildAirportBackdrop(var Mesh: TMeshBuilder; const Settings: TWorldSettings;
  HalfWidth: Single; UpperLevel: Boolean);

implementation

uses System.Math, Escalator_Settings, Escalator_Details;

procedure Block(var Mesh: TMeshBuilder; Color: Cardinal; X0, X1, Y0, Y1, Z0, Z1: Single);
begin
  MeshBeam(Mesh,Color,X0,X1,Z0,Z1,Y0,Y0,Y1-Y0);
end;

procedure Front(var Mesh: TMeshBuilder; Color: Cardinal; X0, X1, Y0, Y1, Z: Single;
  Emissive: Boolean = False);
begin
  Mesh.Face(Color,Vec(X0,Y1,Z),Vec(X1,Y1,Z),Vec(X1,Y0,Z),Vec(X0,Y0,Z),1,Emissive);
end;

procedure Column(var Mesh: TMeshBuilder; Color: Cardinal; X, Z, Top, Bottom, Radius: Single);
const
  Sides = 16;
var
  I: Integer;
  A, B, X0, X1, Z0, Z1: Single;
begin
  for I := 0 to Sides-1 do
  begin
    A := I*2*Pi/Sides;
    B := (I+1)*2*Pi/Sides;
    X0 := X+Radius*Cos(A);
    X1 := X+Radius*Cos(B);
    Z0 := Z+Radius*Sin(A);
    Z1 := Z+Radius*Sin(B);
    Mesh.Face(Color,Vec(X0,Top,Z0),Vec(X0,Bottom,Z0),Vec(X1,Bottom,Z1),Vec(X1,Top,Z1));
  end;
end;

procedure AddAirportLobby(var Mesh: TMeshBuilder; const Settings: TWorldSettings;
  FloorY, RoofY, LowerComb, UpperComb: Single);
var
  Side: Integer;
  Z, X, SignZ: Single;
  Trim, Pillar: Cardinal;
  Text: TFloorText;

  procedure Bench(Center, AtZ: Single);
  var
    Metal: Cardinal;
  begin
    Metal := MixColor(Trim,$444851,0.54);
    Block(Mesh,Metal,Center-56,Center+56,FloorY-48,FloorY-42,AtZ-18,AtZ+20);
    Block(Mesh,Metal,Center-55,Center+55,FloorY-79,FloorY-48,AtZ+17,AtZ+21);
    Block(Mesh,Trim,Center-46,Center-41,FloorY-42,FloorY,AtZ-14,AtZ+16);
    Block(Mesh,Trim,Center+41,Center+46,FloorY-42,FloorY,AtZ-14,AtZ+16);
  end;

  procedure Counter(Center, AtZ: Single);
  begin
    Block(Mesh,$D5DDD9,Center-100,Center+100,FloorY-97,FloorY,AtZ,AtZ+55);
    Block(Mesh,$E6E8E5,Center-103,Center+103,FloorY-102,FloorY-96,AtZ-3,AtZ+58);
    Front(Mesh,$456C78,Center-89,Center+89,FloorY-84,FloorY-62,AtZ-0.2);
    Text.AddToSign(Mesh,'チェックイン',$F8FAF7,Center,FloorY-73,AtZ-0.35,142,13);
    Block(Mesh,$697478,Center-52,Center-24,FloorY-133,FloorY-100,AtZ+25,AtZ+30);
    Block(Mesh,$697478,Center+24,Center+52,FloorY-133,FloorY-100,AtZ+25,AtZ+30);
  end;

begin
  if not Settings.Parts[spScenery].Enabled then Exit;
  Trim := MixColor(Settings.Parts[spScenery].Color,$ACB6BC,0.65);
  Pillar := MixColor(Trim,$F6EEE2,0.79);
  for Side := -1 to 1 do
  begin
    if Side = 0 then Continue;
    X := Side*403;
    Z := LowerComb-115;
    Column(Mesh,Pillar,X,Z,RoofY,FloorY,22);
    Column(Mesh,Trim,X,Z,FloorY-34,FloorY,22.5);
    Z := UpperComb+80;
    Column(Mesh,Pillar,X,Z,RoofY,FloorY,22);
    Column(Mesh,Trim,X,Z,FloorY-34,FloorY,22.5);
    Bench(Side*322,LowerComb+318);
    Bench(Side*477,LowerComb+410);
    Counter(Side*505,UpperComb-112);
    Counter(Side*790,UpperComb+122);
  end;

  SignZ := LowerComb+76;
  Block(Mesh,Trim,-215,-211,FloorY-186,FloorY,SignZ+8,SignZ+13);
  Block(Mesh,Trim,-77,-73,FloorY-186,FloorY,SignZ+8,SignZ+13);
  Block(Mesh,$273840,-222,-66,FloorY-226,FloorY-173,SignZ,SignZ+15);
  Text.AddToSign(Mesh,'1F 出発ロビー',$F6F5F1,-138,FloorY-209,SignZ-0.15,99,14);
  Text.AddToSign(Mesh,'DEPARTURES',$DEE6E8,-138,FloorY-190,SignZ-0.15,97,8.5);
  Front(Mesh,$F4D15E,-210,-205,FloorY-205,FloorY-187,SignZ-0.18,True);
  Mesh.Triangle($F4D15E,Vec(-215,FloorY-202,SignZ-0.18),
    Vec(-200,FloorY-202,SignZ-0.18),Vec(-207.5,FloorY-214,SignZ-0.18),
    Vec(0,0,-1),Vec(0,0,-1),Vec(0,0,-1),1,True);

  if Settings.Parts[spGround].Enabled then
  begin
    TopFace(Mesh,$D7B75D,-86,-77,LowerComb-317,LowerComb-78,FloorY-0.18);
    TopFace(Mesh,$D7B75D,77,86,LowerComb-317,LowerComb-78,FloorY-0.18);
  end;
end;

procedure BuildAirportBackdrop(var Mesh: TMeshBuilder; const Settings: TWorldSettings;
  HalfWidth: Single; UpperLevel: Boolean);
var
  Tint, FloorColor, Frame, WindowColor: Cardinal;
  I: Integer;
  X0, X1, Span: Single;
  Text: TFloorText;

  function Ink(Color: Cardinal): Cardinal;
  begin
    Result := TintColor(Color,Tint);
  end;

begin
  Mesh.Clear;
  Tint := Settings.Parts[spDistant].Color;
  FloorColor := Ink(MixColor(Settings.Parts[spGround].Color,$E1DDD5,0.61));
  if Settings.Parts[spGround].Enabled then
  begin
    // ロビーまたは上階のフロアにつながる待合スペース。
    for I := 0 to 5 do
      TopFace(Mesh,MixColor(FloorColor,$F4EDE4,0.035*I),-HalfWidth,HalfWidth,I*90,(I+1)*90,0);
    TopFace(Mesh,Ink($617985),-79,-66,12,368,-0.20);
    TopFace(Mesh,Ink($617985),66,79,12,368,-0.20);
  end;

  if Settings.Parts[spCeiling].Enabled then
  begin
    Frame := Ink(MixColor(Settings.Parts[spCeiling].Color,$E7EDF0,0.72));
    Block(Mesh,Frame,-412,412,-311,-303,45,501);
  end;

  if not Settings.Parts[spScenery].Enabled then Exit;
  Frame := Ink($ACB8BB);
  WindowColor := Ink($C6DFE7);
  for I := -1 to 1 do
  begin
    if I = 0 then Continue;
    X0 := I*290;
    Column(Mesh,Frame,X0,112,-306,0,18);
    Column(Mesh,Frame,X0,438,-306,0,18);
    // ガラスは外周の奥にだけ置き、エスカレーターの左右を塞がない。
    Span := 0.27*HalfWidth;
    X1 := X0+I*Span;
    Front(Mesh,WindowColor,Min(X0,X1),Max(X0,X1),-262,-18,462,True);
    Block(Mesh,Frame,Min(X0,X1),Max(X0,X1),-19,-14,460,465);
    Block(Mesh,Frame,Min(X0,X1),Max(X0,X1),-267,-262,460,465);
    Block(Mesh,Frame,X0-2.2,X0+2.2,-267,-14,460,464);
    Block(Mesh,Frame,X1-2.2,X1+2.2,-267,-14,460,464);
    Block(Mesh,Ink($C9D3D4),X0-79,X0+79,-97,0,239,298);
    Block(Mesh,Ink($EFF0EA),X0-83,X0+83,-101,-96,235,301);
  end;
  Block(Mesh,Frame,-310,310,-306,-293,108,128);
  Block(Mesh,Ink($294955),-136,136,-292,-237,108,126);
  if UpperLevel then
  begin
    Text.AddToSign(Mesh,'搭乗口',Ink($FFF9E8),0,-275,107.8,114,19);
    Text.AddToSign(Mesh,'BOARDING GATES',Ink($EAEFF0),0,-252,107.8,162,10);
  end else
  begin
    Text.AddToSign(Mesh,'出口',Ink($FFF9E8),0,-275,107.8,114,19);
    Text.AddToSign(Mesh,'EXIT',Ink($EAEFF0),0,-252,107.8,56,10);
  end;
end;

end.
