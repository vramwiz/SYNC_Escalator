unit Escalator_Parameters;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 段数・速度・傾斜角度を登録し、速度トラックをオブジェクト先頭から積分する。

interface

uses
  AviUtl2FilterTypes, Escalator_Settings;

procedure RegisterEscalatorParameters;
// 現在の形状・色・表示設定と、開始時からの Z 移動量、現フレームの運転方向を返す。
// ホスト所有の文字列をコピーし、参照はコールバック外に保持しない。
procedure ReadEscalatorFrame(Video: PFILTER_PROC_VIDEO; out Settings: TEscalatorSettings;
  out Travel: Double; out Direction: TTravelDirection);

implementation

uses
  System.Math, PluginFilterTable, Escalator_Model;

const
  SpeedName = '動作速度';
  StandardSpeed = 100.0;
  MinSpeed = -150.0;
  MaxSpeed = 150.0;
  StepsPerSecond = 1.25;
  WidthChoices: array[0..2] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'1人幅'; Value:Ord(ewSingle)), (Name:'2人幅'; Value:Ord(ewDouble)),
    (Name:nil; Value:0));
  PanelChoices: array[0..2] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'ガラス式'; Value:Ord(pkGlass)), (Name:'金属式'; Value:Ord(pkMetal)),
    (Name:nil; Value:0));
  ColorNames: array[TEscalatorColor] of PWideChar = (
    'ステップ色','ステップ境界線色','手すりベルト色','側板色','本体外装色',
    '床面色','フロア表示文字色');
  LabelNames: array[TLanding] of PWideChar = ('下側フロア','上側フロア');
  LengthNames: array[TLanding] of PWideChar = ('下側の床の長さ','上側の床の長さ');
  DefaultLabels: array[TLanding] of PWideChar = ('1F','2F');

type
  TTrackIntegration = (tiPerFrame, tiConstant, tiSection, tiLinear);

var
  StepsTrack, SpeedTrack, InclineTrack: TFILTER_ITEM_TRACK;
  LengthTracks: array[TLanding] of TFILTER_ITEM_TRACK;
  LabelItems: array[TLanding] of TFILTER_ITEM_STRING;
  WidthItem, PanelItem: TFILTER_ITEM_SELECT;
  SignalItem, BoundaryItem: TFILTER_ITEM_CHECK;
  ColorGroup: TFILTER_ITEM_GROUP;
  ColorItems: array[TEscalatorColor] of TFILTER_ITEM_COLOR;

procedure RegisterEscalatorParameters;
var
  Landing: TLanding;
  Material: TEscalatorColor;
  Color: Cardinal;
begin
  // 初期版の3項目は同じ名称と順序で登録し、保存済みオブジェクトから引き継ぐ。
  AddTrack(StepsTrack,'段数',DefaultSteps,MinSteps,MaxSteps,1);
  AddTrack(SpeedTrack,SpeedName,StandardSpeed,MinSpeed,MaxSpeed,1);
  AddTrack(InclineTrack,'傾斜角度',DefaultIncline,MinIncline,MaxIncline,1);
  AddSelect(WidthItem,'幅',Ord(ewDouble),@WidthChoices[0]);
  AddSelect(PanelItem,'側板の種類',Ord(pkMetal),@PanelChoices[0]);
  AddCheck(SignalItem,'運転方向表示灯',1);
  for Landing := Low(TLanding) to High(TLanding) do
    AddString(LabelItems[Landing],LabelNames[Landing],DefaultLabels[Landing]);
  AddCheck(BoundaryItem,'ステップ境界線',1);
  for Landing := Low(TLanding) to High(TLanding) do
    AddTrack(LengthTracks[Landing],LengthNames[Landing],DefaultFloorLength,MinFloorLength,MaxFloorLength,1);
  AddGroup(ColorGroup,'色設定',0);
  for Material := Low(TEscalatorColor) to High(TEscalatorColor) do
  begin
    Color := DefaultPalette[Material];
    AddColor(ColorItems[Material],ColorNames[Material],
      Byte(Color and $FF),Byte((Color shr 8) and $FF),Byte(Color shr 16));
  end;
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

procedure ReadEscalatorFrame(Video: PFILTER_PROC_VIDEO; out Settings: TEscalatorSettings;
  out Travel: Double; out Direction: TTravelDirection);
var
  FPS, Time, Integral, Speed: Double;
  Landing: TLanding;
  Material: TEscalatorColor;
begin
  Settings.Steps := Floor(Limited(StepsTrack.Value,MinSteps,MaxSteps,DefaultSteps)+0.5);
  Settings.Incline := Floor(Limited(InclineTrack.Value,MinIncline,MaxIncline,DefaultIncline)+0.5);
  Settings.Width := ewDouble;
  if WidthItem.Value = Ord(ewSingle) then Settings.Width := ewSingle;
  Settings.Panel := pkMetal;
  if PanelItem.Value = Ord(pkGlass) then Settings.Panel := pkGlass;
  Settings.ShowSignal := SignalItem.Value <> 0;
  Settings.ShowBoundary := BoundaryItem.Value <> 0;
  for Landing := Low(TLanding) to High(TLanding) do
  begin
    Settings.FloorLength[Landing] := Floor(Limited(LengthTracks[Landing].Value,
      MinFloorLength,MaxFloorLength,DefaultFloorLength)+0.5);
    Settings.FloorLabel[Landing] := string(LabelItems[Landing].Value);
  end;
  for Material := Low(TEscalatorColor) to High(TEscalatorColor) do
    with ColorItems[Material] do
      Settings.Colors[Material] := (Cardinal(R) shl 16) or (Cardinal(G) shl 8) or Cardinal(B);
  Speed := Limited(SpeedTrack.Value,MinSpeed,MaxSpeed,StandardSpeed);
  Direction := tdStopped;
  if Speed > 0 then Direction := tdUp
  else if Speed < 0 then Direction := tdDown;
  Time := Limited(Video^.Object_^.Time,0,1E9,0);
  FPS := 30;
  if (Video^.Scene <> nil) and (Video^.Scene^.Rate > 0) and
    (Video^.Scene^.Scale > 0) then FPS := Video^.Scene^.Rate/Video^.Scene^.Scale;
  if not IntegrateSpeed(Video,Time,FPS,Integral) then
    Integral := Speed*Time;
  Travel := Integral*(StepPitch*StepsPerSecond/StandardSpeed);
end;

end.
