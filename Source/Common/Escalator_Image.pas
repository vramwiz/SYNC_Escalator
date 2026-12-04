unit Escalator_Image;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 指定された背景画像ファイルから先頭フレームを WIC で読み込む。

interface

uses Winapi.Windows;

type
  TFrontImage = record
  private
    FPath: string;
    FFile: TWin32FileAttributeData;
    FExists, FHasAlpha: Boolean;
    FWidth, FHeight: Integer;
    FPixels: TArray<Cardinal>;
    procedure Decode(const FileName: string);
  public
    procedure Update(const FileName: string);
    // 透明画素の色が境界ににじまないよう、乗算済み RGBA を補間する。
    function Sample(U, V: Double): Cardinal;
    property HasAlpha: Boolean read FHasAlpha;
    property Width: Integer read FWidth;
    property Height: Integer read FHeight;
  end;

implementation

uses System.Math, Winapi.ActiveX, Winapi.Wincodec, Escalator_Scene;

procedure TFrontImage.Decode(const FileName: string);
var
  Factory: IWICImagingFactory;
  Decoder: IWICBitmapDecoder;
  Frame: IWICBitmapFrameDecode;
  Converter: IWICFormatConverter;
  W, H, Pixel: Cardinal;
begin
  if Failed(CoCreateInstance(CLSID_WICImagingFactory,nil,CLSCTX_INPROC_SERVER,
    IWICImagingFactory,Factory)) then Exit;
  if Failed(Factory.CreateDecoderFromFilename(PWideChar(FileName),GUID_VendorMicrosoft,
    GENERIC_READ,WICDecodeMetadataCacheOnDemand,Decoder)) then Exit;
  if Failed(Decoder.GetFrame(0,Frame)) or Failed(Frame.GetSize(W,H)) then Exit;
  if (W = 0) or (H = 0) or (W > MaxDimension) or (H > MaxDimension) or
    (W*H > MaxPixels) then Exit;
  if Failed(Factory.CreateFormatConverter(Converter)) or
    Failed(Converter.Initialize(Frame,GUID_WICPixelFormat32bppPRGBA,WICBitmapDitherTypeNone,
      nil,0,WICBitmapPaletteTypeCustom)) then Exit;
  SetLength(FPixels,W*H);
  if Failed(Converter.CopyPixels(nil,W*SizeOf(Cardinal),W*H*SizeOf(Cardinal),
    PByte(@FPixels[0]))) then
  begin
    FPixels := nil;
    Exit;
  end;
  FWidth := W;
  FHeight := H;
  for Pixel in FPixels do
    if Pixel shr 24 <> 255 then
    begin
      FHasAlpha := True;
      Break;
    end;
end;

procedure TFrontImage.Update(const FileName: string);
var
  Info: TWin32FileAttributeData;
  Exists: Boolean;
  Status: HRESULT;
begin
  Info := Default(TWin32FileAttributeData);
  Exists := (FileName <> '') and GetFileAttributesEx(PWideChar(FileName),
    GetFileExInfoStandard,@Info) and ((Info.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY) = 0);
  if (FileName = FPath) and (Exists = FExists) and
    (Info.nFileSizeLow = FFile.nFileSizeLow) and (Info.nFileSizeHigh = FFile.nFileSizeHigh) and
    (CompareFileTime(Info.ftLastWriteTime,FFile.ftLastWriteTime) = 0) then Exit;
  FPath := FileName;
  FFile := Info;
  FExists := Exists;
  FPixels := nil;
  FWidth := 0;
  FHeight := 0;
  FHasAlpha := False;
  if not Exists then Exit;

  Status := CoInitializeEx(nil,COINIT_MULTITHREADED);
  if Failed(Status) and (Status <> RPC_E_CHANGED_MODE) then Exit;
  try
    Decode(FileName);
  finally
    if Succeeded(Status) then CoUninitialize;
  end;
end;

function Interpolate(A, B, Weight: Cardinal): Cardinal; inline;
const
  Mask = $00FF00FF;
  RoundChannels = $00800080;
var
  RB, GA: Cardinal;
begin
  RB := ((A and Mask)*(256-Weight)+(B and Mask)*Weight+RoundChannels) shr 8;
  GA := ((A shr 8) and Mask)*(256-Weight)+((B shr 8) and Mask)*Weight+RoundChannels;
  Result := (RB and Mask) or (GA and $FF00FF00);
end;

function TexelCoordinate(Value: Double; Size: Integer): Integer; inline;
var
  Last: Integer;
begin
  // 上位ビットは画素番号、下位 8 ビットは隣の画素との補間量。
  Last := (Size-1) shl 8;
  Result := Trunc(Value*Size*256-127.5);
  if Result < 0 then Result := 0
  else if Result > Last then Result := Last;
end;

function TFrontImage.Sample(U, V: Double): Cardinal;
var
  X, Y, X0, X1, Y0, Y1, FX, FY: Integer;
  A, B, C, D: Cardinal;
begin
  X := TexelCoordinate(U,FWidth);
  Y := TexelCoordinate(V,FHeight);
  X0 := X shr 8;
  Y0 := Y shr 8;
  X1 := Min(X0+1,FWidth-1);
  Y1 := Min(Y0+1,FHeight-1);
  FX := X and $FF;
  FY := Y and $FF;
  A := FPixels[Y0*FWidth+X0];
  B := FPixels[Y0*FWidth+X1];
  C := FPixels[Y1*FWidth+X0];
  D := FPixels[Y1*FWidth+X1];
  Result := Interpolate(Interpolate(A,B,FX),Interpolate(C,D,FX),FY);
end;

end.
