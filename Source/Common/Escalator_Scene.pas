unit Escalator_Scene;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 施設と視点の設定。速度を積算した秒数から乗降中の視点と踏段の位相を求める。

interface

uses Escalator_Settings, Escalator_Model, Motion_Gaze;

type
  TSceneKind = (skStation, skMall, skAirport, skWalkway);
  TScenePart = (spGround, spFoundation, spRail, spSideWall, spCeiling, spLight,
    spScenery, spDistant, spStairs, spOpposite, spSignal, spFloorLabel);
  TPartStyle = record
    Enabled: Boolean;
    Color: Cardinal;
  end;
  TPartStyles = array[TScenePart] of TPartStyle;

  TWorldSettings = record
    Kind: TSceneKind;
    Machine: TEscalatorSettings;
    Parts: TPartStyles;
    Seed, Lights: Integer;
    function SameAs(const Other: TWorldSettings): Boolean;
  end;

  TSceneSettings = record
    World: TWorldSettings;
    Direction: TTravelDirection; // 踏段の運転方向。
    ReversePlayback: Boolean; // 上りを向いたまま終点から上りの経路を評価する。
    EyeHeight, EyeX, VanishingX, VanishingY, Bob: Double;
    Gaze: TGazeOffset;
    Background: Boolean;
    BackgroundColor: Cardinal;
    BackgroundPath: string;
    BackgroundScale, BackgroundX, BackgroundY, BackgroundZ: Double;
  end;

  TScenePose = record
    X, Y, Z, VanishingX, VanishingY: Single;
    ForwardSign: Integer; // カメラの前方。+1 はモデルの Z 正方向。
    TreadTravel: Double; // モデルへ渡す符号付きの搬送量。
    MainSignal, OppositeSignal: TTravelDirection;
  end;

const
  UnitsPerMeter = 100.0;
  DefaultEyeHeight = 1.57;
  DefaultVanishingY = 0.0;
  DefaultBackground = $CCD2D6;
  DefaultPartColors: array[TScenePart] of Cardinal = (
    $B0A8A0,$606A74,$34383E,$DDCFC1,$BCB6AE,$FFF1D7,
    $84756B,$FFFFFF,$999695,$868D91,$FFFFFF,$FFDA4C);
  MaxDimension = 8192;
  MaxPixels = 16777216;

// 組み立て済みの Model と標準速度換算の経過秒数から視点と踏段の位相を返す。
// 停止中は同じ秒数を評価し、Running は運転方向表示灯の点灯に使う。
function ScenePose(const Settings: TSceneSettings; Model: TEscalatorModel;
  Clock: Double; Running: Boolean): TScenePose;

implementation

uses System.Math;

const
  WalkSpeed = 118.0;
  CarrySpeed = 42.0;
  WalkInDistance = 370.0;
  MallWalkInDistance = 225.0;
  WalkwayWalkInDistance = 320.0;
  WalkOutDistance = 290.0;
  BlendTime = 0.80;
  StopTime = 0.60;
  LookAhead = 320.0;
  StopDistance = 0.5*StopTime*WalkSpeed;
  BlendDistance = BlendTime*(WalkSpeed+CarrySpeed)*0.5;
  WalkInTime = (WalkInDistance-BlendDistance)/WalkSpeed+BlendTime;
  MallWalkInTime = (MallWalkInDistance-BlendDistance)/WalkSpeed+BlendTime;
  WalkwayWalkInTime = (WalkwayWalkInDistance-BlendDistance)/WalkSpeed+BlendTime;
  WalkOutTime = (WalkOutDistance-BlendDistance-StopDistance)/WalkSpeed+BlendTime+StopTime;

function TWorldSettings.SameAs(const Other: TWorldSettings): Boolean;
var
  Part: TScenePart;
begin
  if (Kind <> Other.Kind) or (Seed <> Other.Seed) or (Lights <> Other.Lights) or
    not Machine.SameAs(Other.Machine) then Exit(False);
  for Part := Low(TScenePart) to High(TScenePart) do
    if (Parts[Part].Enabled <> Other.Parts[Part].Enabled) or
      (Parts[Part].Color <> Other.Parts[Part].Color) then Exit(False);
  Result := True;
end;

function Smooth(T: Double): Double;
begin
  T := EnsureRange(T,0.0,1.0);
  Result := T*T*(3-2*T);
end;

function RampIntegral(T: Double): Double;
begin
  Result := T*T*T*(1-0.5*T);
end;

function LeavingDistance(Time: Double): Double;
begin
  // 滑らかに補間した速度の積分。乗る前はこの式を逆向きに使う。
  if Time >= BlendTime then Exit(BlendDistance+(Time-BlendTime)*WalkSpeed);
  Result := CarrySpeed*Time+(WalkSpeed-CarrySpeed)*BlendTime*RampIntegral(Time/BlendTime);
end;

function WalkingBob(Distance: Double): Double;
var
  Phase: Double;
begin
  Phase := 2*Pi*Distance/70;
  Result := (3.2*Sin(Phase)-0.5*Cos(2*Phase))*Smooth(Distance/52);
end;

function ScenePose(const Settings: TSceneSettings; Model: TEscalatorModel;
  Clock: Double; Running: Boolean): TScenePose;
var
  RouteTime, FromBoard, RideTime, BoardZ, ExitZ, Distance, AfterRide, Bob, Grade, Look: Double;
  ApproachDistance, ApproachTime: Double;
begin
  Result.MainSignal := tdStopped;
  Result.OppositeSignal := tdStopped;
  Result.ForwardSign := 1;
  BoardZ := Model.LowerComb+0.5*Model.Pitch;
  ExitZ := Model.UpperComb-0.5*Model.Pitch;
  if (Settings.Direction = tdDown) and not Settings.ReversePlayback then
  begin
    Result.ForwardSign := -1;
    BoardZ := Model.UpperComb-0.5*Model.Pitch;
    ExitZ := Model.LowerComb+0.5*Model.Pitch;
  end;
  if Running then
  begin
    Result.MainSignal := Settings.Direction;
    if Settings.Direction = tdUp then Result.OppositeSignal := tdDown
    else Result.OppositeSignal := tdUp;
  end;

  ApproachDistance := WalkInDistance;
  ApproachTime := WalkInTime;
  case Settings.World.Kind of
    skMall, skAirport:
      begin
        ApproachDistance := MallWalkInDistance;
        ApproachTime := MallWalkInTime;
      end;
    skWalkway:
      begin
        ApproachDistance := WalkwayWalkInDistance;
        ApproachTime := WalkwayWalkInTime;
      end;
  end;
  RideTime := Abs(ExitZ-BoardZ)/CarrySpeed;
  RouteTime := Max(0,Clock);
  // 「下り」は上りと同じ視線のまま、歩行と搬送の経路を終点からたどる。
  if Settings.ReversePlayback then RouteTime := ApproachTime+RideTime+WalkOutTime-RouteTime;
  FromBoard := RouteTime-ApproachTime;
  // 乗る位置で踏段の中心と一致するよう、走路の水平部で位相を合わせる。
  Result.TreadTravel := -Model.PhaseOffset+Result.ForwardSign*FromBoard*CarrySpeed;
  // 経路の終点で視点を止めた後も、踏段とベルトの運転は続く。
  FromBoard := Max(-ApproachTime,FromBoard);
  Bob := 0;
  if FromBoard < 0 then
  begin
    Distance := LeavingDistance(-FromBoard);
    Result.Z := BoardZ-Result.ForwardSign*Distance;
    Bob := WalkingBob(Distance)*Smooth((ApproachDistance-Distance)/55);
  end else if FromBoard <= RideTime then
    Result.Z := BoardZ+Result.ForwardSign*FromBoard*CarrySpeed
  else
  begin
    AfterRide := FromBoard-RideTime;
    if AfterRide < WalkOutTime-StopTime then Distance := LeavingDistance(AfterRide)
    else Distance := WalkOutDistance-WalkSpeed*StopTime*
      RampIntegral(EnsureRange((WalkOutTime-AfterRide)/StopTime,0.0,1.0));
    Result.Z := ExitZ+Result.ForwardSign*Distance;
    Bob := WalkingBob(Distance)*Smooth((WalkOutDistance-Distance)/55);
  end;
  Result.X := Settings.EyeX*Result.ForwardSign*UnitsPerMeter;
  Result.Y := Model.DeckY(Result.Z)-Settings.EyeHeight*UnitsPerMeter-Bob*Settings.Bob;
  Result.VanishingX := Settings.VanishingX;
  // 下りでは傾斜の先を見て、降りるにつれて水平な通路へ視線を戻す。
  Grade := (Model.DeckY(Result.Z)-Model.DeckY(Result.Z+Result.ForwardSign*LookAhead))/LookAhead;
  Look := 20*Grade;
  if Result.ForwardSign < 0 then Look := 74*Grade;
  Result.VanishingY := Settings.VanishingY+Look;
end;

end.
