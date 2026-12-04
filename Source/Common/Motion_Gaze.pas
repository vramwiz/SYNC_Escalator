unit Motion_Gaze;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 移動経路から独立した見渡し。任意の時刻から相対角度を求める。

interface

type
  TGazeOffset = record
    Yaw, Pitch: Double;
  end;

const
  DefaultGazeX = 0.5;
  DefaultGazeY = 0.2;
  DefaultGazePeriod = 8.0;
  MinGazePeriod = 1.0;
  MaxGazePeriod = 60.0;
  MaxGazeAngleX = 30.0;
  MaxGazeAngleY = 20.0;

// Elapsed と Period は秒。戻り値は基準視線から右・上へ向ける角度（度）。
function EvaluateGaze(Elapsed, Period, AngleX, AngleY: Double): TGazeOffset;

implementation

uses System.Math;

function Phase(Cycles, Ratio: Double): Double;
begin
  Result := 2*Pi*Frac(Cycles/Ratio);
end;

function EvaluateGaze(Elapsed, Period, AngleX, AngleY: Double): TGazeOffset;
var
  Cycles, Neutral, Weight, YawPhase, PitchPhase: Double;
begin
  Result := Default(TGazeOffset);
  if not ((Elapsed > 0) and (Period > 0)) or IsInfinite(Elapsed) or IsInfinite(Period) then Exit;
  if (AngleX = 0) and (AngleY = 0) then Exit;
  Cycles := Elapsed/EnsureRange(Period,MinGazePeriod,MaxGazePeriod);

  // 数周期ごとに正面に留まり、前後を滑らかにつなぐ。
  Neutral := Frac(Cycles/2.75);
  Weight := EnsureRange((Min(Neutral,1-Neutral)-0.055)/0.17,0.0,1.0);
  Weight := Weight*Weight*(3-2*Weight);

  // 軸ごとに違う周期と位相で揺らぎを入れ、同じ軌跡の繰り返しを抑える。
  if (AngleX > 0) and not IsInfinite(AngleX) then
  begin
    YawPhase := Phase(Cycles,1)+0.37*Sin(Phase(Cycles,3.10));
    Result.Yaw := AngleX*Weight*(0.76*Sin(YawPhase)+0.24*Sin(Phase(Cycles,1.70)+0.46));
  end;
  if (AngleY > 0) and not IsInfinite(AngleY) then
  begin
    PitchPhase := Phase(Cycles,1.43)+1.02-0.33*Sin(Phase(Cycles,2.77));
    Result.Pitch := AngleY*Weight*(0.73*Sin(PitchPhase)+0.27*Sin(Phase(Cycles,1.91)+1.61));
  end;
end;

end.
