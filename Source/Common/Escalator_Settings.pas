unit Escalator_Settings;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// モデルの構成、各部の色と運転方向を定義する。

interface

type
  TLanding = (ldLower, ldUpper);
  TEscalatorWidth = (ewSingle, ewDouble);
  TPanelKind = (pkGlass, pkMetal);
  TTravelDirection = (tdStopped, tdUp, tdDown);
  TEscalatorColor = (ecStep, ecBoundary, ecBelt, ecPanel, ecBody, ecFloor, ecLabel);
  TEscalatorPalette = array[TEscalatorColor] of Cardinal;
  TFloorLengths = array[TLanding] of Integer;
  TFloorLabels = array[TLanding] of string;

  TEscalatorSettings = record
    Steps, Incline: Integer;
    Flat: Boolean;
    Width: TEscalatorWidth;
    Panel: TPanelKind;
    ShowSignal, ShowBoundary, ShowGround, ShowFoundation, ShowRail: Boolean;
    SignalTint: Cardinal;
    FloorLength: TFloorLengths; // 既定の長さを 100 とする。
    FloorLabel: TFloorLabels;
    Colors: TEscalatorPalette;  // $RRGGBB
    // 固定モデルを再利用できるか判定する。時間と運転状態は描画時に別途評価する。
    function SameAs(const Other: TEscalatorSettings): Boolean;
  end;

const
  DefaultPalette: TEscalatorPalette =
    ($666D71,$EDC14A,$30363B,$87989F,$4A555E,$9CA6A9,$FFDA4C);
  MinFloorLength = 50;
  DefaultFloorLength = 100;
  MaxFloorLength = 250;

// 基準色と白・黒・周辺色を混ぜて、部品の明暗を作る。
function MixColor(Base, Other: Cardinal; Weight: Single): Cardinal;

// 2 色をチャンネルごとに乗算する。白を指定した場合は元の色を保つ。
function TintColor(Color, Tint: Cardinal): Cardinal;

implementation

uses
  System.SysUtils;

function TEscalatorSettings.SameAs(const Other: TEscalatorSettings): Boolean;
begin
  Result := (Steps = Other.Steps) and (Incline = Other.Incline) and
    (Flat = Other.Flat) and (Width = Other.Width) and (Panel = Other.Panel) and
    (ShowSignal = Other.ShowSignal) and (ShowBoundary = Other.ShowBoundary) and
    (ShowGround = Other.ShowGround) and (ShowFoundation = Other.ShowFoundation) and
    (ShowRail = Other.ShowRail) and (SignalTint = Other.SignalTint) and
    CompareMem(@FloorLength,@Other.FloorLength,SizeOf(FloorLength)) and
    CompareMem(@Colors,@Other.Colors,SizeOf(Colors)) and
    (FloorLabel[ldLower] = Other.FloorLabel[ldLower]) and
    (FloorLabel[ldUpper] = Other.FloorLabel[ldUpper]);
end;

function MixColor(Base, Other: Cardinal; Weight: Single): Cardinal;

  function Channel(Shift: Integer): Cardinal;
  var
    A, B: Integer;
  begin
    A := (Base shr Shift) and $FF;
    B := (Other shr Shift) and $FF;
    Result := Round(A+(B-A)*Weight);
  end;

begin
  Result := (Channel(16) shl 16) or (Channel(8) shl 8) or Channel(0);
end;

function TintColor(Color, Tint: Cardinal): Cardinal;
begin
  Result := (((Color shr 16) and $FF)*((Tint shr 16) and $FF) div 255 shl 16) or
    (((Color shr 8) and $FF)*((Tint shr 8) and $FF) div 255 shl 8) or
    ((Color and $FF)*(Tint and $FF) div 255);
end;

end.
