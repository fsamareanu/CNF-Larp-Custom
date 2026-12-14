// Reassemble textual DXIL through the Windows SDK, validate it, and write
// only a new file. Caller supplies an isolated output directory.
#include <windows.h>
#include <dxcapi.h>
#include <wrl/client.h>
#include <cstdio>
using Microsoft::WRL::ComPtr;

static bool succeeded(IDxcOperationResult* result) {
    HRESULT status = E_FAIL;
    if (SUCCEEDED(result->GetStatus(&status)) && SUCCEEDED(status)) return true;
    ComPtr<IDxcBlobEncoding> errors;
    if (SUCCEEDED(result->GetErrorBuffer(&errors)) && errors)
        fwrite(errors->GetBufferPointer(), 1, errors->GetBufferSize(), stderr);
    return false;
}

int wmain(int argc, wchar_t** argv) {
    if (argc != 3) return 2;
    ComPtr<IDxcUtils> utils;
    ComPtr<IDxcAssembler> assembler;
    ComPtr<IDxcValidator> validator;
    if (FAILED(DxcCreateInstance(CLSID_DxcUtils, IID_PPV_ARGS(&utils))) ||
        FAILED(DxcCreateInstance(CLSID_DxcAssembler, IID_PPV_ARGS(&assembler))) ||
        FAILED(DxcCreateInstance(CLSID_DxcValidator, IID_PPV_ARGS(&validator)))) return 3;
    ComPtr<IDxcBlobEncoding> source;
    UINT32 encoding = DXC_CP_UTF8;
    if (FAILED(utils->LoadFile(argv[1], &encoding, &source))) return 4;
    ComPtr<IDxcOperationResult> assembled;
    if (FAILED(assembler->AssembleToContainer(source.Get(), &assembled)) ||
        !succeeded(assembled.Get())) return 5;
    ComPtr<IDxcBlob> shader;
    if (FAILED(assembled->GetResult(&shader)) || !shader) return 6;
    ComPtr<IDxcOperationResult> validated;
    if (FAILED(validator->Validate(shader.Get(), DxcValidatorFlags_InPlaceEdit, &validated)) ||
        !succeeded(validated.Get())) return 7;
    auto out = CreateFileW(argv[2], GENERIC_WRITE, 0, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (out == INVALID_HANDLE_VALUE) return 8;
    DWORD written = 0;
    const auto length = shader->GetBufferSize();
    const bool ok = length <= MAXDWORD &&
        WriteFile(out, shader->GetBufferPointer(), static_cast<DWORD>(length), &written, nullptr) &&
        written == length;
    return (CloseHandle(out) && ok) ? 0 : 9;
}
