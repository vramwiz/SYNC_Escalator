unit Escalator_Parameters;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// GUI の登録と評価。ホストの文字列は描画コールバック内でコピーする。

interface

uses AviUtl2FilterTypes, Escalator_Scene;

// 名称と選択肢は保存済みプロジェクトからも参照される。
procedure RegisterEscalatorParameters;
// Video から現フレームの値を読み、設定と標準速度換算の経過秒数を返す。
// ホストのポインターは保存せず、背景ファイル名などは文字列にコピーする。
procedure ReadEscalatorFrame(Video: PFILTER_PROC_VIDEO; out Settings: TSceneSettings;
  out Clock: Double; out Running: Boolean);

implementation

uses System.Math, PluginFilterTable, Escalator_Model, Escalator_Settings, Motion_Gaze;

const
  SpeedName = '速度';
  StandardSpeed = 100.0;
  MinSpeed = 0.0;
  MaxSpeed = 300.0;
  DefaultSeed = 2026;
  DefaultLights = 16;
  AutoPanel = 2;
  HideWhenDifferent = 1;
  SceneChoices: array[0..4] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'駅'; Value:Ord(skStation)), (Name:'商業施設'; Value:Ord(skMall)),
    (Name:'空港'; Value:Ord(skAirport)), (Name:'動く歩道'; Value:Ord(skWalkway)),
    (Name:nil; Value:0));
  DownView = Ord(High(TTravelDirection))+1;
  DirectionChoices: array[0..3] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'上り'; Value:Ord(tdUp)), (Name:'下り'; Value:Ord(tdDown)),
    (Name:'下り視点'; Value:DownView), (Name:nil; Value:0));
  WalkwayDirectionChoices: array[0..2] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'上り'; Value:Ord(tdUp)), (Name:'下り'; Value:Ord(tdDown)), (Name:nil; Value:0));
  WidthChoices: array[0..2] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'1人幅'; Value:Ord(ewSingle)), (Name:'2人幅'; Value:Ord(ewDouble)),
    (Name:nil; Value:0));
  PanelChoices: array[0..3] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'種類に合わせる'; Value:AutoPanel), (Name:'ガラス式'; Value:Ord(pkGlass)), (Name:'金属式'; Value:Ord(pkMetal)),
    (Name:nil; Value:0));
  PartNames: array[TScenePart] of PWideChar = (
    '床・地面','土台','手すり','側壁','天井','照明','周辺景観','遠景',
    '通常階段','反対側エスカレーター','運転方向表示灯','フロア表示');
  PartColorNames: array[TScenePart] of PWideChar = (
    '床・地面の色','土台の色','手すりの色','側壁の色','天井の色','照明の色',
    '周辺景観の色','遠景の色','通常階段の色','反対側エスカレーターの色',
    '運転方向表示灯の色','フロア表示の色');
  LabelNames: array[TLanding] of PWideChar = ('下側フロア','上側フロア');
  DefaultLabels: array[TLanding] of PWideChar = ('1F','2F');

type
  TTrackIntegration = (tiPerFrame, tiConstant, tiSection, tiLinear);

var
  KindItem, DirectionItem, WalkwayDirectionItem, WidthItem, PanelItem: TFILTER_ITEM_SELECT;
  StepsTrack, EyeHeightTrack, EyeXTrack, VanishingXTrack, VanishingYTrack,
  GazeXTrack, GazeYTrack, GazePeriodTrack, SpeedTrack, OffsetTrack, BobTrack, SeedTrack, LightsTrack, InclineTrack,
  BackgroundScaleTrack, BackgroundXTrack, BackgroundYTrack, BackgroundZTrack: TFILTER_ITEM_TRACK;
  BackgroundItem, BoundaryItem: TFILTER_ITEM_CHECK;
  BackgroundColor, StepColor, BoundaryColor, PanelColor: TFILTER_ITEM_COLOR;
  BackgroundFile: TFILTER_ITEM_FILE;
  BackgroundGroup, PartsGroup, MachineGroup, AmountGroup: TFILTER_ITEM_GROUP;
  LabelItems: array[TLanding] of TFILTER_ITEM_STRING;
  PartChecks: array[TScenePart] of TFILTER_ITEM_CHECK;
  PartColors: array[TScenePart] of TFILTER_ITEM_COLOR;
  AirportWallsRule, AirportWallColorRule, AirportStairsRule, AirportStairsColorRule: TFILTER_ITEM_HIDE_RULE;
  WalkwayInclineRule, WalkwayStairsRule, WalkwayStairsColorRule, WalkwayUpperFloorRule,
  WalkwayEscalatorDirectionRule, EscalatorWalkwayDirectionRule: TFILTER_ITEM_HIDE_RULE;

procedure AddRGB(var Item: TFILTER_ITEM_COLOR; Name: PWideChar; Color: Cardinal);
begin
  AddColor(Item,Name,Byte(Color and $FF),Byte((Color shr 8) and $FF),Byte(Color shr 16));
end;

function ReadRGB(const Item: TFILTER_ITEM_COLOR): Cardinal;
begin
  Result := (Cardinal(Item.R) shl 16) or (Cardinal(Item.G) shl 8) or Item.B;
end;

procedure RegisterEscalatorParameters;
var
  Part: TScenePart;
  Landing: TLanding;
begin
  AddSelect(KindItem,'種類',Ord(skStation),@SceneChoices[0]);
  AddTrack(StepsTrack,'段数',DefaultSteps,MinSteps,MaxSteps,1);
  AddSelect(WidthItem,'エスカレーターの幅',Ord(ewDouble),@WidthChoices[0]);
  AddTrack(EyeHeightTrack,'視点の高さ',DefaultEyeHeight,0.35,4,0.01);
  AddTrack(EyeXTrack,'視点中心X',0,-1.5,1.5,0.01);
  AddTrack(VanishingXTrack,'消失点X',0,-45,45,0.1);
  AddTrack(VanishingYTrack,'消失点Y',DefaultVanishingY,-45,45,0.1);
  AddTrack(GazeXTrack,'見渡し角度X',DefaultGazeX,0,MaxGazeAngleX,0.1);
  AddTrack(GazeYTrack,'見渡し角度Y',DefaultGazeY,0,MaxGazeAngleY,0.1);
  AddTrack(GazePeriodTrack,'見渡し周期',DefaultGazePeriod,MinGazePeriod,MaxGazePeriod,0.1);
  AddSelect(DirectionItem,'昇降方向',Ord(tdUp),@DirectionChoices[0]);
  AddSelect(WalkwayDirectionItem,'進行方向',Ord(tdUp),@WalkwayDirectionChoices[0]);
  AddTrack(SpeedTrack,SpeedName,StandardSpeed,MinSpeed,MaxSpeed,1);
  AddTrack(OffsetTrack,'開始オフセット(秒)',0,0,3600,0.01);
  AddTrack(BobTrack,'上下動の強さ',100,0,250,1);
  AddCheck(BackgroundItem,'背景',1);
  AddRGB(BackgroundColor,'背景色',DefaultBackground);

  AddGroup(BackgroundGroup,'背景設定',0);
  AddFile(BackgroundFile,'背景画像ファイル','',
    '画像ファイル (*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.tif;*.tiff)'#0+
    '*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.tif;*.tiff'#0'すべてのファイル (*.*)'#0'*.*'#0);
  AddTrack(BackgroundScaleTrack,'画像拡大率',100,1,1000,1);
  AddTrack(BackgroundXTrack,'背景X',0,-40,40,0.01);
  AddTrack(BackgroundYTrack,'背景Y',0,-40,40,0.01);
  AddTrack(BackgroundZTrack,'背景Z',0,-40,40,0.01);

  AddGroup(PartsGroup,'描画パーツ',0);
  for Part := Low(TScenePart) to High(TScenePart) do
  begin
    AddCheck(PartChecks[Part],PartNames[Part],1);
    AddRGB(PartColors[Part],PartColorNames[Part],DefaultPartColors[Part]);
  end;

  AddGroup(MachineGroup,'エスカレーター詳細',0);
  AddTrack(InclineTrack,'傾斜角度',DefaultIncline,MinIncline,MaxIncline,1);
  AddSelect(PanelItem,'側板の種類',AutoPanel,@PanelChoices[0]);
  for Landing := Low(TLanding) to High(TLanding) do
    AddString(LabelItems[Landing],LabelNames[Landing],DefaultLabels[Landing]);
  AddCheck(BoundaryItem,'ステップ境界線',1);
  AddRGB(StepColor,'ステップ色',DefaultPalette[ecStep]);
  AddRGB(BoundaryColor,'ステップ境界線色',DefaultPalette[ecBoundary]);
  AddRGB(PanelColor,'側板色',DefaultPalette[ecPanel]);

  AddGroup(AmountGroup,'自動生成',0);
  AddTrack(SeedTrack,'シード値',DefaultSeed,0,999999,1);
  AddTrack(LightsTrack,'照明の生成数',DefaultLights,0,80,1);
  AddHideRule(AirportWallsRule,PartNames[spSideWall],'種類',Ord(skAirport));
  AddHideRule(AirportWallColorRule,PartColorNames[spSideWall],'種類',Ord(skAirport));
  AddHideRule(AirportStairsRule,PartNames[spStairs],'種類',Ord(skAirport));
  AddHideRule(AirportStairsColorRule,PartColorNames[spStairs],'種類',Ord(skAirport));
  AddHideRule(WalkwayInclineRule,'傾斜角度','種類',Ord(skWalkway));
  AddHideRule(WalkwayStairsRule,PartNames[spStairs],'種類',Ord(skWalkway));
  AddHideRule(WalkwayStairsColorRule,PartColorNames[spStairs],'種類',Ord(skWalkway));
  AddHideRule(WalkwayUpperFloorRule,LabelNames[ldUpper],'種類',Ord(skWalkway));
  AddHideRule(WalkwayEscalatorDirectionRule,'昇降方向','種類',Ord(skWalkway));
  AddHideRule(EscalatorWalkwayDirectionRule,'進行方向','種類',Ord(skWalkway),HideWhenDifferent);
end;


function Limited(Value, Lower, Upper, DefaultValue: Double): Double;
begin
  if IsNan(Value) or IsInfinite(Value) then Exit(DefaultValue);
  Result := EnsureRange(Value,Lower,Upper);
end;

function IntegrateSpeed(Video: PFILTER_PROC_VIDEO; Time, FPS: Double;
  out Integral: Double): Boolean;
var
  Edit: PEDIT_SECTION;
  Obj: POBJECT_INFO;
  Info: TTrackInfo;
  Section, Sections: Integer;
  StartFrame, EndFrame, LastFrame, Target, A, B, Mid, Offset, Speed: Double;
  Integration: TTrackIntegration;
  Mode: string;

  function Sample(Frame: Double; out Value: Double): Boolean;
  begin
    Result := Edit^.GetEffectTrackValue(Obj^.EffectHandle,SpeedName,Min(Frame,LastFrame),@Value);
    if Result then Value := Limited(Value,MinSpeed,MaxSpeed,StandardSpeed);
  end;

begin
  Result := False;
  Integral := 0;
  Edit := Video^.Edit;
  Obj := Video^.Object_;
  if (Edit = nil) or (Obj^.EffectHandle = nil) or
    not Assigned(Edit^.GetEffectTrackValue) or (Obj^.FrameE < Obj^.FrameS) then Exit;

  Sections := 1;
  if (Obj^.Handle <> nil) and Assigned(Edit^.GetObjectSectionNum) and
    Assigned(Edit^.GetObjectSectionFrame) then
    Sections := Max(1,Edit^.GetObjectSectionNum(Obj^.Handle));

  Integration := tiPerFrame;
  Info := Default(TTrackInfo);
  if Assigned(Edit^.GetEffectTrackInfo) and
    Edit^.GetEffectTrackInfo(Obj^.EffectHandle,SpeedName,@Info,SizeOf(Info)) then
  begin
    Mode := Info.Mode;
    if Mode = '' then Integration := tiConstant
    else if (Mode = '瞬間移動') and (Sections > 1) then Integration := tiSection
    else if (Mode = '直線移動') and not (Info.Accelerate or Info.Decelerate or
      Info.TimeControl) then Integration := tiLinear;
  end;

  LastFrame := Obj^.FrameE;
  Target := Min(Obj^.FrameS+Time*FPS,LastFrame+1);
  StartFrame := Obj^.FrameS;
  for Section := 0 to Sections-1 do
  begin
    if StartFrame >= Target then Break;
    EndFrame := Target;
    if Section+1 < Sections then
    begin
      EndFrame := Edit^.GetObjectSectionFrame(Obj^.Handle,Section+1);
      if (EndFrame <= StartFrame) or (EndFrame > LastFrame) then Exit;
      EndFrame := Min(EndFrame,Target);
    end else if StartFrame < LastFrame then
      EndFrame := Min(EndFrame,LastFrame);

    case Integration of
      tiConstant, tiSection:
        begin
          if not Sample(StartFrame,Speed) then Exit;
          Integral := Integral+Speed*(EndFrame-StartFrame);
        end;
      tiLinear:
        begin
          // 直線移動は区間の中点で積分し、中間点の前後を混ぜない。
          Mid := StartFrame+0.5*(EndFrame-StartFrame);
          if not Sample(Mid,Speed) then Exit;
          Integral := Integral+Speed*(EndFrame-StartFrame);
        end;
      tiPerFrame:
        begin
          // イージングや移動スクリプトはフレームごとに２点で評価する。
          // 毎回同じ始点から積分し、描画順や前回の速度には依存しない。
          A := StartFrame;
          while A < EndFrame do
          begin
            B := Min(A+1,EndFrame);
            Mid := A+0.5*(B-A);
            Offset := (B-A)*0.288675134594813;
            if not Sample(Mid-Offset,Speed) then Exit;
            Integral := Integral+0.5*Speed*(B-A);
            if not Sample(Mid+Offset,Speed) then Exit;
            Integral := Integral+0.5*Speed*(B-A);
            A := B;
          end;
        end;
    end;
    StartFrame := EndFrame;
  end;
  if StartFrame < Target then
  begin
    if not Sample(StartFrame,Speed) then Exit;
    Integral := Integral+Speed*(Target-StartFrame);
  end;
  Integral := Integral/FPS;
  Result := True;
end;


procedure ReadEscalatorFrame(Video: PFILTER_PROC_VIDEO; out Settings: TSceneSettings;
  out Clock: Double; out Running: Boolean);
var
  FPS, Time, Integral, Speed: Double;
  Landing: TLanding;
  Part: TScenePart;
begin
  Settings.World.Kind := skStation;
  if InRange(KindItem.Value,Ord(Low(TSceneKind)),Ord(High(TSceneKind))) then
    Settings.World.Kind := TSceneKind(KindItem.Value);
  Settings.World.Seed := Round(Limited(SeedTrack.Value,0,999999,DefaultSeed));
  Settings.World.Lights := Round(Limited(LightsTrack.Value,0,80,DefaultLights));
  for Part := Low(TScenePart) to High(TScenePart) do
  begin
    Settings.World.Parts[Part].Enabled := PartChecks[Part].Value <> 0;
    Settings.World.Parts[Part].Color := ReadRGB(PartColors[Part]);
  end;
  with Settings.World.Machine do
  begin
    Steps := Round(Limited(StepsTrack.Value,MinSteps,MaxSteps,DefaultSteps));
    Incline := Round(Limited(InclineTrack.Value,MinIncline,MaxIncline,DefaultIncline));
    Width := ewDouble;
    if WidthItem.Value = Ord(ewSingle) then Width := ewSingle;
    Panel := pkMetal;
    if (PanelItem.Value = Ord(pkGlass)) or
      ((PanelItem.Value = AutoPanel) and (Settings.World.Kind in [skMall,skAirport,skWalkway])) then Panel := pkGlass;
    Flat := Settings.World.Kind = skWalkway;
    ShowSignal := Settings.World.Parts[spSignal].Enabled;
    SignalTint := Settings.World.Parts[spSignal].Color;
    ShowBoundary := BoundaryItem.Value <> 0;
    ShowGround := Settings.World.Parts[spGround].Enabled;
    ShowFoundation := Settings.World.Parts[spFoundation].Enabled;
    ShowRail := Settings.World.Parts[spRail].Enabled;
    for Landing := Low(TLanding) to High(TLanding) do
    begin
      FloorLength[Landing] := DefaultFloorLength;
      if Settings.World.Parts[spFloorLabel].Enabled then
        FloorLabel[Landing] := string(LabelItems[Landing].Value);
    end;
    if Flat then FloorLabel[ldUpper] := FloorLabel[ldLower];
    Colors[ecStep] := ReadRGB(StepColor);
    Colors[ecBoundary] := ReadRGB(BoundaryColor);
    Colors[ecBelt] := Settings.World.Parts[spRail].Color;
    Colors[ecPanel] := ReadRGB(PanelColor);
    Colors[ecBody] := Settings.World.Parts[spFoundation].Color;
    Colors[ecFloor] := Settings.World.Parts[spGround].Color;
    Colors[ecLabel] := Settings.World.Parts[spFloorLabel].Color;
  end;

  Settings.EyeHeight := Limited(EyeHeightTrack.Value,0.35,4,DefaultEyeHeight);
  Settings.EyeX := Limited(EyeXTrack.Value,-1.5,1.5,0);
  Settings.VanishingX := Limited(VanishingXTrack.Value,-45,45,0);
  Settings.VanishingY := Limited(VanishingYTrack.Value,-45,45,DefaultVanishingY);
  Settings.Bob := Limited(BobTrack.Value,0,250,100)/100;
  Settings.Direction := tdUp;
  Settings.ReversePlayback := False;
  if Settings.World.Kind = skWalkway then
  begin
    if WalkwayDirectionItem.Value = Ord(tdDown) then Settings.Direction := tdDown;
  end else
    case DirectionItem.Value of
      Ord(tdDown):
        begin
          Settings.Direction := tdDown;
          Settings.ReversePlayback := True;
        end;
      DownView: Settings.Direction := tdDown;
    end;
  Settings.Background := BackgroundItem.Value <> 0;
  Settings.BackgroundColor := ReadRGB(BackgroundColor);
  Settings.BackgroundPath := string(BackgroundFile.Value);
  Settings.BackgroundScale := Limited(BackgroundScaleTrack.Value,1,1000,100)/100;
  Settings.BackgroundX := Limited(BackgroundXTrack.Value,-40,40,0)*UnitsPerMeter;
  Settings.BackgroundY := Limited(BackgroundYTrack.Value,-40,40,0)*UnitsPerMeter;
  Settings.BackgroundZ := Limited(BackgroundZTrack.Value,-40,40,0)*UnitsPerMeter;

  Time := Limited(Video^.Object_^.Time,0,1E9,0);
  // 速度トラックで積分する前の秒数を使い、途中停止中も見渡しを続ける。
  Settings.Gaze := EvaluateGaze(Time,Limited(GazePeriodTrack.Value,MinGazePeriod,MaxGazePeriod,DefaultGazePeriod),
    Limited(GazeXTrack.Value,0,MaxGazeAngleX,DefaultGazeX),
    Limited(GazeYTrack.Value,0,MaxGazeAngleY,DefaultGazeY));
  FPS := 30;
  if (Video^.Scene <> nil) and (Video^.Scene^.Rate > 0) and
    (Video^.Scene^.Scale > 0) then FPS := Video^.Scene^.Rate/Video^.Scene^.Scale;
  Speed := Limited(SpeedTrack.Value,MinSpeed,MaxSpeed,StandardSpeed);
  Running := Speed > 0;
  if not IntegrateSpeed(Video,Time,FPS,Integral) then Integral := Speed*Time;
  Clock := Limited(OffsetTrack.Value,0,3600,0)+Integral/StandardSpeed;
end;

end.
