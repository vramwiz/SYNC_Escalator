library SYNC_Escalator;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// エスカレーターの AviUtl2 DLL 境界。登録関数と最低対応バージョンを公開する。

{$ALIGN 8}

uses
  AviUtl2FilterTypes in 'Source\Lib\AviUtl2FilterTypes.pas',
  PluginFilterTable in 'Source\Lib\FilterTable\PluginFilterTable.pas',
  Escalator_Settings in 'Source\Common\Escalator_Settings.pas',
  Escalator_Mesh in 'Source\Common\Escalator_Mesh.pas',
  Escalator_Details in 'Source\Common\Escalator_Details.pas',
  Escalator_Model in 'Source\Common\Escalator_Model.pas',
  Motion_Gaze in 'Source\Common\Motion_Gaze.pas',
  Escalator_Scene in 'Source\Common\Escalator_Scene.pas',
  Escalator_World in 'Source\Common\Escalator_World.pas',
  Escalator_Concourse in 'Source\Common\Escalator_Concourse.pas',
  Escalator_Mall in 'Source\Common\Escalator_Mall.pas',
  Escalator_Airport in 'Source\Common\Escalator_Airport.pas',
  Escalator_Walkway in 'Source\Common\Escalator_Walkway.pas',
  Escalator_Image in 'Source\Common\Escalator_Image.pas',
  Escalator_Renderer in 'Source\Common\Escalator_Renderer.pas',
  Escalator_Parameters in 'Source\Plugin\Filter\Escalator_Parameters.pas',
  SYNC_Escalator_FilterPlugin in 'Source\Plugin\Filter\SYNC_Escalator_FilterPlugin.pas';

{$R *.res}

// 対応ホストでテーブルを初期化し、成功時に 1 を返す。
function InitializePlugin(Version: Cardinal): Byte; cdecl;
begin
  Result := 0;
  try
    if Version < ESCALATOR_REQUIRED_VERSION then Exit;
    GetEscalatorFilterTable;
    Result := 1;
  except
    // 初期化失敗は戻り値でホストへ伝える。
  end;
end;

// エフェクト単位の描画資源はホストの func_destroy で解放する。
procedure UninitializePlugin; cdecl;
begin
end;

function RequiredVersion: Cardinal; cdecl;
begin
  Result := ESCALATOR_REQUIRED_VERSION;
end;

// DLL 所有の登録テーブルを返す。取得失敗時は nil を返す。
function GetFilterPluginTable: PFILTER_PLUGIN_TABLE; cdecl;
begin
  Result := nil;
  try
    Result := GetEscalatorFilterTable;
  except
    // 登録失敗時はテーブルを返さずホスト側へ判断を委ねる。
  end;
end;

exports
  RequiredVersion name 'RequiredVersion',
  InitializePlugin name 'InitializePlugin',
  UninitializePlugin name 'UninitializePlugin',
  GetFilterPluginTable name 'GetFilterPluginTable';

begin
end.
