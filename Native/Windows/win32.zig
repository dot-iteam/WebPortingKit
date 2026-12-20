// Minimal Windows SDK ABI declarations used by the native bridge.
// Runtime APIs belong to the linked system libraries.
// Extracted from SDK declarations with Zig 0.17; keep in sync with ABI validation.

pub const wchar_t = c_ushort;

pub const DWORD = c_ulong;

pub const PVOID = ?*anyopaque;

pub const ULONG_PTR = c_ulonglong;

pub const ULONG = c_ulong;

pub const ULONGLONG = c_ulonglong;

pub const LONGLONG = c_longlong;

pub const WORD = c_ushort;

pub const BYTE = u8;

pub const USHORT = c_ushort;

pub const UCHAR = u8;

pub const PUCHAR = [*c]UCHAR;

pub const WINBOOL = c_int;

pub const BOOL = c_int;

pub const PBYTE = [*c]BYTE;

pub const LPDWORD = [*c]DWORD;

pub const LPVOID = ?*anyopaque;

pub const UINT_PTR = c_ulonglong;

pub const LONG_PTR = c_longlong;

pub const PULONG_PTR = [*c]c_ulonglong;

pub const SIZE_T = ULONG_PTR;

pub const CHAR = u8;

pub const LONG = c_long;

pub const WCHAR = wchar_t;

pub const LPWSTR = [*c]WCHAR;

pub const PWSTR = [*c]WCHAR;

pub const LPCWSTR = [*c]const WCHAR;

pub const LPSTR = [*c]CHAR;

pub const LPCSTR = [*c]const CHAR;

pub const HANDLE = ?*anyopaque;

const struct_unnamed_4 = extern struct {
    LowPart: DWORD = 0,
    HighPart: LONG = 0,
};

const struct_unnamed_5 = extern struct {
    LowPart: DWORD = 0,
    HighPart: LONG = 0,
};

pub const union__LARGE_INTEGER = extern union {
    unnamed_0: struct_unnamed_4,
    u: struct_unnamed_5,
    QuadPart: LONGLONG,
};

pub const LARGE_INTEGER = union__LARGE_INTEGER;

pub const struct__GUID = extern struct {
    Data1: c_ulong = 0,
    Data2: c_ushort = 0,
    Data3: c_ushort = 0,
    Data4: [8]u8 = @import("std").mem.zeroes([8]u8),
};

pub const GUID = struct__GUID;

pub const struct__RTL_RUN_ONCE = extern struct {
    Ptr: PVOID = null,
};

pub const RTL_RUN_ONCE = struct__RTL_RUN_ONCE;

pub const PRTL_RUN_ONCE = [*c]struct__RTL_RUN_ONCE;

pub const struct__RTL_SRWLOCK = extern struct {
    Ptr: PVOID = null,
};

pub const RTL_SRWLOCK = struct__RTL_SRWLOCK;

pub const struct__TP_CALLBACK_INSTANCE = opaque {};

pub const PTP_CALLBACK_INSTANCE = ?*struct__TP_CALLBACK_INSTANCE;

pub const struct__TP_CALLBACK_ENVIRON_V3 = opaque {};

pub const TP_CALLBACK_ENVIRON_V3 = struct__TP_CALLBACK_ENVIRON_V3;

pub const PTP_CALLBACK_ENVIRON = ?*TP_CALLBACK_ENVIRON_V3;

pub const struct__TP_TIMER = opaque {};

pub const PTP_TIMER = ?*struct__TP_TIMER;

pub const PTP_TIMER_CALLBACK = ?*const fn (Instance: PTP_CALLBACK_INSTANCE, Context: PVOID, Timer: PTP_TIMER) callconv(.winapi) void;

pub const struct__UNICODE_STRING = extern struct {
    Length: USHORT = 0,
    MaximumLength: USHORT = 0,
    Buffer: PWSTR = null,
};

pub const UNICODE_STRING = struct__UNICODE_STRING;

pub const struct__FILETIME = extern struct {
    dwLowDateTime: DWORD = 0,
    dwHighDateTime: DWORD = 0,
};

pub const FILETIME = struct__FILETIME;

pub const PFILETIME = [*c]struct__FILETIME;

pub const struct__SECURITY_ATTRIBUTES = extern struct {
    nLength: DWORD = 0,
    lpSecurityDescriptor: LPVOID = null,
    bInheritHandle: WINBOOL = 0,
};

pub const LPSECURITY_ATTRIBUTES = [*c]struct__SECURITY_ATTRIBUTES;

const struct_unnamed_140 = extern struct {
    Offset: DWORD = 0,
    OffsetHigh: DWORD = 0,
};

const union_unnamed_139 = extern union {
    unnamed_0: struct_unnamed_140,
    Pointer: PVOID,
};

pub const struct__OVERLAPPED = extern struct {
    Internal: ULONG_PTR = 0,
    InternalHigh: ULONG_PTR = 0,
    unnamed_0: union_unnamed_139 = @import("std").mem.zeroes(union_unnamed_139),
    hEvent: HANDLE = null,
};

pub const OVERLAPPED = struct__OVERLAPPED;

pub const LPOVERLAPPED = [*c]struct__OVERLAPPED;

pub const PTHREAD_START_ROUTINE = ?*const fn (lpThreadParameter: LPVOID) callconv(.winapi) DWORD;

pub const LPTHREAD_START_ROUTINE = PTHREAD_START_ROUTINE;

pub extern fn GetLastError() callconv(.winapi) DWORD;

pub extern fn SetLastError(dwErrCode: DWORD) callconv(.winapi) void;

pub const struct__BY_HANDLE_FILE_INFORMATION = extern struct {
    dwFileAttributes: DWORD = 0,
    ftCreationTime: FILETIME = @import("std").mem.zeroes(FILETIME),
    ftLastAccessTime: FILETIME = @import("std").mem.zeroes(FILETIME),
    ftLastWriteTime: FILETIME = @import("std").mem.zeroes(FILETIME),
    dwVolumeSerialNumber: DWORD = 0,
    nFileSizeHigh: DWORD = 0,
    nFileSizeLow: DWORD = 0,
    nNumberOfLinks: DWORD = 0,
    nFileIndexHigh: DWORD = 0,
    nFileIndexLow: DWORD = 0,
};

pub const BY_HANDLE_FILE_INFORMATION = struct__BY_HANDLE_FILE_INFORMATION;

pub const LPBY_HANDLE_FILE_INFORMATION = [*c]struct__BY_HANDLE_FILE_INFORMATION;

pub extern fn GetFileInformationByHandle(hFile: HANDLE, lpFileInformation: LPBY_HANDLE_FILE_INFORMATION) callconv(.winapi) WINBOOL;

pub extern fn CreateFileW(lpFileName: LPCWSTR, dwDesiredAccess: DWORD, dwShareMode: DWORD, lpSecurityAttributes: LPSECURITY_ATTRIBUTES, dwCreationDisposition: DWORD, dwFlagsAndAttributes: DWORD, hTemplateFile: HANDLE) callconv(.winapi) HANDLE;

pub extern fn GetFileType(hFile: HANDLE) callconv(.winapi) DWORD;

pub extern fn GetFinalPathNameByHandleW(hFile: HANDLE, lpszFilePath: LPWSTR, cchFilePath: DWORD, dwFlags: DWORD) callconv(.winapi) DWORD;

pub extern fn ReadFile(hFile: HANDLE, lpBuffer: LPVOID, nNumberOfBytesToRead: DWORD, lpNumberOfBytesRead: LPDWORD, lpOverlapped: LPOVERLAPPED) callconv(.winapi) WINBOOL;

pub extern fn CloseHandle(hObject: HANDLE) callconv(.winapi) WINBOOL;

pub extern fn GetHandleInformation(hObject: HANDLE, lpdwFlags: LPDWORD) callconv(.winapi) WINBOOL;

pub extern fn CreateIoCompletionPort(FileHandle: HANDLE, ExistingCompletionPort: HANDLE, CompletionKey: ULONG_PTR, NumberOfConcurrentThreads: DWORD) callconv(.winapi) HANDLE;

pub extern fn GetQueuedCompletionStatus(CompletionPort: HANDLE, lpNumberOfBytesTransferred: LPDWORD, lpCompletionKey: PULONG_PTR, lpOverlapped: [*c]LPOVERLAPPED, dwMilliseconds: DWORD) callconv(.winapi) WINBOOL;

pub extern fn CreateThread(lpThreadAttributes: LPSECURITY_ATTRIBUTES, dwStackSize: SIZE_T, lpStartAddress: LPTHREAD_START_ROUTINE, lpParameter: LPVOID, dwCreationFlags: DWORD, lpThreadId: LPDWORD) callconv(.winapi) HANDLE;

pub const SRWLOCK = RTL_SRWLOCK;

pub const PSRWLOCK = [*c]RTL_SRWLOCK;

pub const INIT_ONCE = RTL_RUN_ONCE;

pub const PINIT_ONCE = PRTL_RUN_ONCE;

pub const PINIT_ONCE_FN = ?*const fn (InitOnce: PINIT_ONCE, Parameter: PVOID, Context: [*c]PVOID) callconv(.winapi) WINBOOL;

pub extern fn ReleaseSRWLockExclusive(SRWLock: PSRWLOCK) callconv(.winapi) void;

pub extern fn ReleaseSRWLockShared(SRWLock: PSRWLOCK) callconv(.winapi) void;

pub extern fn AcquireSRWLockExclusive(SRWLock: PSRWLOCK) callconv(.winapi) void;

pub extern fn AcquireSRWLockShared(SRWLock: PSRWLOCK) callconv(.winapi) void;

pub extern fn InitOnceExecuteOnce(InitOnce: PINIT_ONCE, InitFn: PINIT_ONCE_FN, Parameter: PVOID, Context: [*c]LPVOID) callconv(.winapi) WINBOOL;

pub extern fn GetTickCount64() callconv(.winapi) ULONGLONG;

pub extern fn CreateThreadpoolTimer(pfnti: PTP_TIMER_CALLBACK, pv: PVOID, pcbe: PTP_CALLBACK_ENVIRON) callconv(.winapi) PTP_TIMER;

pub extern fn SetThreadpoolTimer(pti: PTP_TIMER, pftDueTime: PFILETIME, msPeriod: DWORD, msWindowLength: DWORD) callconv(.winapi) void;

pub extern fn CloseThreadpoolTimer(pti: PTP_TIMER) callconv(.winapi) void;

pub const u_short = c_ushort;

pub const u_long = c_ulong;

pub const SOCKET = UINT_PTR;

pub const struct_sockaddr = extern struct {
    sa_family: u_short = 0,
    sa_data: [14]u8 = @import("std").mem.zeroes([14]u8),
};

pub const struct_WSAData = extern struct {
    wVersion: WORD = 0,
    wHighVersion: WORD = 0,
    iMaxSockets: c_ushort = 0,
    iMaxUdpDg: c_ushort = 0,
    lpVendorInfo: [*c]u8 = null,
    szDescription: [257]u8 = @import("std").mem.zeroes([257]u8),
    szSystemStatus: [129]u8 = @import("std").mem.zeroes([129]u8),
};

pub const WSADATA = struct_WSAData;

pub const LPWSADATA = [*c]struct_WSAData;

pub const struct_sockaddr_storage = extern struct {
    ss_family: c_short = 0,
    __ss_pad1: [6]u8 = @import("std").mem.zeroes([6]u8),
    __ss_align: c_longlong = 0,
    __ss_pad2: [112]u8 = @import("std").mem.zeroes([112]u8),
};

pub const LPWSAOVERLAPPED = [*c]struct__OVERLAPPED;

pub const struct__WSABUF = extern struct {
    len: u_long = 0,
    buf: [*c]u8 = null,
};

pub const WSABUF = struct__WSABUF;

pub const LPWSABUF = [*c]struct__WSABUF;

pub const GROUP = c_uint;

pub const struct__WSAPROTOCOLCHAIN = extern struct {
    ChainLen: c_int = 0,
    ChainEntries: [7]DWORD = @import("std").mem.zeroes([7]DWORD),
};

pub const WSAPROTOCOLCHAIN = struct__WSAPROTOCOLCHAIN;

pub const struct__WSAPROTOCOL_INFOW = extern struct {
    dwServiceFlags1: DWORD = 0,
    dwServiceFlags2: DWORD = 0,
    dwServiceFlags3: DWORD = 0,
    dwServiceFlags4: DWORD = 0,
    dwProviderFlags: DWORD = 0,
    ProviderId: GUID = @import("std").mem.zeroes(GUID),
    dwCatalogEntryId: DWORD = 0,
    ProtocolChain: WSAPROTOCOLCHAIN = @import("std").mem.zeroes(WSAPROTOCOLCHAIN),
    iVersion: c_int = 0,
    iAddressFamily: c_int = 0,
    iMaxSockAddr: c_int = 0,
    iMinSockAddr: c_int = 0,
    iSocketType: c_int = 0,
    iProtocol: c_int = 0,
    iProtocolMaxOffset: c_int = 0,
    iNetworkByteOrder: c_int = 0,
    iSecurityScheme: c_int = 0,
    dwMessageSize: DWORD = 0,
    dwProviderReserved: DWORD = 0,
    szProtocol: [256]WCHAR = @import("std").mem.zeroes([256]WCHAR),
};

pub const LPWSAPROTOCOL_INFOW = [*c]struct__WSAPROTOCOL_INFOW;

pub const LPWSAOVERLAPPED_COMPLETION_ROUTINE = ?*const fn (dwError: DWORD, cbTransferred: DWORD, lpOverlapped: LPWSAOVERLAPPED, dwFlags: DWORD) callconv(.winapi) void;

pub const SOCKADDR_STORAGE = struct_sockaddr_storage;

pub extern fn bind(s: SOCKET, name: [*c]const struct_sockaddr, namelen: c_int) callconv(.winapi) c_int;

pub extern fn closesocket(s: SOCKET) callconv(.winapi) c_int;

pub extern fn ioctlsocket(s: SOCKET, cmd: c_long, argp: [*c]u_long) callconv(.winapi) c_int;

pub extern fn getsockname(s: SOCKET, name: [*c]struct_sockaddr, namelen: [*c]c_int) callconv(.winapi) c_int;

pub extern fn listen(s: SOCKET, backlog: c_int) callconv(.winapi) c_int;

pub extern fn ntohs(netshort: u_short) callconv(.winapi) u_short;

pub extern fn recv(s: SOCKET, buf: [*c]u8, len: c_int, flags: c_int) callconv(.winapi) c_int;

pub extern fn setsockopt(s: SOCKET, level: c_int, optname: c_int, optval: [*c]const u8, optlen: c_int) callconv(.winapi) c_int;

pub extern fn shutdown(s: SOCKET, how: c_int) callconv(.winapi) c_int;

pub extern fn WSAStartup(wVersionRequested: WORD, lpWSAData: LPWSADATA) callconv(.winapi) c_int;

pub extern fn WSACleanup() callconv(.winapi) c_int;

pub extern fn WSASetLastError(iError: c_int) callconv(.winapi) void;

pub extern fn WSAGetLastError() callconv(.winapi) c_int;

pub extern fn WSAIoctl(s: SOCKET, dwIoControlCode: DWORD, lpvInBuffer: LPVOID, cbInBuffer: DWORD, lpvOutBuffer: LPVOID, cbOutBuffer: DWORD, lpcbBytesReturned: LPDWORD, lpOverlapped: LPWSAOVERLAPPED, lpCompletionRoutine: LPWSAOVERLAPPED_COMPLETION_ROUTINE) callconv(.winapi) c_int;

pub extern fn WSARecv(s: SOCKET, lpBuffers: LPWSABUF, dwBufferCount: DWORD, lpNumberOfBytesRecvd: LPDWORD, lpFlags: LPDWORD, lpOverlapped: LPWSAOVERLAPPED, lpCompletionRoutine: LPWSAOVERLAPPED_COMPLETION_ROUTINE) callconv(.winapi) c_int;

pub extern fn WSASend(s: SOCKET, lpBuffers: LPWSABUF, dwBufferCount: DWORD, lpNumberOfBytesSent: LPDWORD, dwFlags: DWORD, lpOverlapped: LPWSAOVERLAPPED, lpCompletionRoutine: LPWSAOVERLAPPED_COMPLETION_ROUTINE) callconv(.winapi) c_int;

pub extern fn WSASocketW(af: c_int, @"type": c_int, protocol: c_int, lpProtocolInfo: LPWSAPROTOCOL_INFOW, g: GROUP, dwFlags: DWORD) callconv(.winapi) SOCKET;

pub const struct_addrinfo = extern struct {
    ai_flags: c_int = 0,
    ai_family: c_int = 0,
    ai_socktype: c_int = 0,
    ai_protocol: c_int = 0,
    ai_addrlen: usize = 0,
    ai_canonname: [*c]u8 = null,
    ai_addr: [*c]struct_sockaddr = null,
    ai_next: [*c]struct_addrinfo = null,
};

pub const ADDRINFOA = struct_addrinfo;

pub const LPADDRINFO = [*c]ADDRINFOA;

pub extern fn getaddrinfo(nodename: [*c]const u8, servname: [*c]const u8, hints: [*c]const struct_addrinfo, res: [*c][*c]struct_addrinfo) callconv(.winapi) c_int;

pub extern fn freeaddrinfo(pAddrInfo: LPADDRINFO) callconv(.winapi) void;

pub const LPFN_ACCEPTEX = ?*const fn (sListenSocket: SOCKET, sAcceptSocket: SOCKET, lpOutputBuffer: PVOID, dwReceiveDataLength: DWORD, dwLocalAddressLength: DWORD, dwRemoteAddressLength: DWORD, lpdwBytesReceived: LPDWORD, lpOverlapped: LPOVERLAPPED) callconv(.winapi) WINBOOL;

pub const NTSTATUS = LONG;

pub const PUNICODE_STRING = [*c]UNICODE_STRING;

pub const struct__SecHandle = extern struct {
    dwLower: ULONG_PTR = 0,
    dwUpper: ULONG_PTR = 0,
};

pub const SecHandle = struct__SecHandle;

pub const PSecHandle = [*c]struct__SecHandle;

pub const SEC_WCHAR = WCHAR;

pub const SECURITY_STATUS = LONG;

pub const CredHandle = SecHandle;

pub const PCredHandle = PSecHandle;

pub const CtxtHandle = SecHandle;

pub const PCtxtHandle = PSecHandle;

pub const SECURITY_INTEGER = LARGE_INTEGER;

pub const PTimeStamp = [*c]SECURITY_INTEGER;

pub const struct__SecBuffer = extern struct {
    cbBuffer: c_ulong = 0,
    BufferType: c_ulong = 0,
    pvBuffer: ?*anyopaque = null,
};

pub const SecBuffer = struct__SecBuffer;

pub const PSecBuffer = [*c]struct__SecBuffer;

pub const struct__SecBufferDesc = extern struct {
    ulVersion: c_ulong = 0,
    cBuffers: c_ulong = 0,
    pBuffers: PSecBuffer = null,
};

pub const SecBufferDesc = struct__SecBufferDesc;

pub const PSecBufferDesc = [*c]struct__SecBufferDesc;

pub const SecApplicationProtocolNegotiationExt_ALPN: c_int = 2;

pub const enum__SEC_APPLICATION_PROTOCOL_NEGOTIATION_EXT = c_uint;

pub const SEC_APPLICATION_PROTOCOL_NEGOTIATION_EXT = enum__SEC_APPLICATION_PROTOCOL_NEGOTIATION_EXT;

pub const struct__SEC_APPLICATION_PROTOCOL_LIST = extern struct {
    ProtoNegoExt: SEC_APPLICATION_PROTOCOL_NEGOTIATION_EXT = @import("std").mem.zeroes(SEC_APPLICATION_PROTOCOL_NEGOTIATION_EXT),
    ProtocolListSize: c_ushort = 0,
    ProtocolList: [1]u8 = @import("std").mem.zeroes([1]u8),
};

pub const SEC_APPLICATION_PROTOCOL_LIST = struct__SEC_APPLICATION_PROTOCOL_LIST;

pub const struct__SEC_APPLICATION_PROTOCOLS = extern struct {
    ProtocolListsSize: c_ulong = 0,
    ProtocolLists: [1]SEC_APPLICATION_PROTOCOL_LIST = @import("std").mem.zeroes([1]SEC_APPLICATION_PROTOCOL_LIST),
};

pub const SEC_APPLICATION_PROTOCOLS = struct__SEC_APPLICATION_PROTOCOLS;

pub const struct__SecPkgContext_StreamSizes = extern struct {
    cbHeader: c_ulong = 0,
    cbTrailer: c_ulong = 0,
    cbMaximumMessage: c_ulong = 0,
    cBuffers: c_ulong = 0,
    cbBlockSize: c_ulong = 0,
};

pub const SecPkgContext_StreamSizes = struct__SecPkgContext_StreamSizes;

pub const SecApplicationProtocolNegotiationStatus_None: c_int = 0;

pub const SecApplicationProtocolNegotiationStatus_Success: c_int = 1;

pub const enum__SEC_APPLICATION_PROTOCOL_NEGOTIATION_STATUS = c_uint;

pub const SEC_APPLICATION_PROTOCOL_NEGOTIATION_STATUS = enum__SEC_APPLICATION_PROTOCOL_NEGOTIATION_STATUS;

pub const struct__SecPkgContext_ApplicationProtocol = extern struct {
    ProtoNegoStatus: SEC_APPLICATION_PROTOCOL_NEGOTIATION_STATUS = @import("std").mem.zeroes(SEC_APPLICATION_PROTOCOL_NEGOTIATION_STATUS),
    ProtoNegoExt: SEC_APPLICATION_PROTOCOL_NEGOTIATION_EXT = @import("std").mem.zeroes(SEC_APPLICATION_PROTOCOL_NEGOTIATION_EXT),
    ProtocolIdSize: u8 = 0,
    ProtocolId: [255]u8 = @import("std").mem.zeroes([255]u8),
};

pub const SecPkgContext_ApplicationProtocol = struct__SecPkgContext_ApplicationProtocol;

pub const SEC_GET_KEY_FN = ?*const fn (Arg: ?*anyopaque, Principal: ?*anyopaque, KeyVer: c_ulong, Key: [*c]?*anyopaque, Status: [*c]SECURITY_STATUS) callconv(.winapi) void;

pub extern fn AcquireCredentialsHandleW(pszPrincipal: [*c]SEC_WCHAR, pszPackage: [*c]SEC_WCHAR, fCredentialUse: c_ulong, pvLogonId: ?*anyopaque, pAuthData: ?*anyopaque, pGetKeyFn: SEC_GET_KEY_FN, pvGetKeyArgument: ?*anyopaque, phCredential: PCredHandle, ptsExpiry: PTimeStamp) callconv(.winapi) SECURITY_STATUS;

pub extern fn FreeCredentialsHandle(phCredential: PCredHandle) callconv(.winapi) SECURITY_STATUS;

pub extern fn AcceptSecurityContext(phCredential: PCredHandle, phContext: PCtxtHandle, pInput: PSecBufferDesc, fContextReq: c_ulong, TargetDataRep: c_ulong, phNewContext: PCtxtHandle, pOutput: PSecBufferDesc, pfContextAttr: [*c]c_ulong, ptsExpiry: PTimeStamp) callconv(.winapi) SECURITY_STATUS;

pub extern fn CompleteAuthToken(phContext: PCtxtHandle, pToken: PSecBufferDesc) callconv(.winapi) SECURITY_STATUS;

pub extern fn DeleteSecurityContext(phContext: PCtxtHandle) callconv(.winapi) SECURITY_STATUS;

pub extern fn ApplyControlToken(phContext: PCtxtHandle, pInput: PSecBufferDesc) callconv(.winapi) SECURITY_STATUS;

pub extern fn QueryContextAttributesW(phContext: PCtxtHandle, ulAttribute: c_ulong, pBuffer: ?*anyopaque) callconv(.winapi) SECURITY_STATUS;

pub extern fn EncryptMessage(phContext: PCtxtHandle, fQOP: c_ulong, pMessage: PSecBufferDesc, MessageSeqNo: c_ulong) callconv(.winapi) SECURITY_STATUS;

pub extern fn DecryptMessage(phContext: PCtxtHandle, pMessage: PSecBufferDesc, MessageSeqNo: c_ulong, pfQOP: [*c]c_ulong) callconv(.winapi) SECURITY_STATUS;

pub const ALG_ID = c_uint;

pub const struct__CRYPTOAPI_BLOB = extern struct {
    cbData: DWORD = 0,
    pbData: [*c]BYTE = null,
};

pub const CRYPT_INTEGER_BLOB = struct__CRYPTOAPI_BLOB;

pub const CRYPT_OBJID_BLOB = struct__CRYPTOAPI_BLOB;

pub const CERT_NAME_BLOB = struct__CRYPTOAPI_BLOB;

pub const HCRYPTPROV_LEGACY = ULONG_PTR;

pub const struct__BCryptBuffer = extern struct {
    cbBuffer: ULONG = 0,
    BufferType: ULONG = 0,
    pvBuffer: PVOID = null,
};

pub const BCryptBuffer = struct__BCryptBuffer;

pub const PBCryptBuffer = [*c]struct__BCryptBuffer;

pub const struct__BCryptBufferDesc = extern struct {
    ulVersion: ULONG = 0,
    cBuffers: ULONG = 0,
    pBuffers: PBCryptBuffer = null,
};

pub const BCryptBufferDesc = struct__BCryptBufferDesc;

pub const BCRYPT_ALG_HANDLE = PVOID;

pub const BCRYPT_KEY_HANDLE = PVOID;

pub extern fn BCryptExportKey(hKey: BCRYPT_KEY_HANDLE, hExportKey: BCRYPT_KEY_HANDLE, pszBlobType: LPCWSTR, pbOutput: PUCHAR, cbOutput: ULONG, pcbResult: [*c]ULONG, dwFlags: ULONG) callconv(.winapi) NTSTATUS;

pub extern fn BCryptDestroyKey(hKey: BCRYPT_KEY_HANDLE) callconv(.winapi) NTSTATUS;

pub extern fn BCryptGenRandom(hAlgorithm: BCRYPT_ALG_HANDLE, pbBuffer: PUCHAR, cbBuffer: ULONG, dwFlags: ULONG) callconv(.winapi) NTSTATUS;

pub const NCryptBuffer = BCryptBuffer;

pub const NCryptBufferDesc = BCryptBufferDesc;

pub const NCRYPT_HANDLE = ULONG_PTR;

pub const NCRYPT_PROV_HANDLE = ULONG_PTR;

pub const NCRYPT_KEY_HANDLE = ULONG_PTR;

pub extern fn NCryptOpenStorageProvider(phProvider: [*c]NCRYPT_PROV_HANDLE, pszProviderName: LPCWSTR, dwFlags: DWORD) callconv(.winapi) SECURITY_STATUS;

pub extern fn NCryptImportKey(hProvider: NCRYPT_PROV_HANDLE, hImportKey: NCRYPT_KEY_HANDLE, pszBlobType: LPCWSTR, pParameterList: [*c]NCryptBufferDesc, phKey: [*c]NCRYPT_KEY_HANDLE, pbData: PBYTE, cbData: DWORD, dwFlags: DWORD) callconv(.winapi) SECURITY_STATUS;

pub extern fn NCryptExportKey(hKey: NCRYPT_KEY_HANDLE, hExportKey: NCRYPT_KEY_HANDLE, pszBlobType: LPCWSTR, pParameterList: [*c]NCryptBufferDesc, pbOutput: PBYTE, cbOutput: DWORD, pcbResult: [*c]DWORD, dwFlags: DWORD) callconv(.winapi) SECURITY_STATUS;

pub extern fn NCryptDeleteKey(hKey: NCRYPT_KEY_HANDLE, dwFlags: DWORD) callconv(.winapi) SECURITY_STATUS;

pub extern fn NCryptFreeObject(hObject: NCRYPT_HANDLE) callconv(.winapi) SECURITY_STATUS;

pub const struct__CRYPT_BIT_BLOB = extern struct {
    cbData: DWORD = 0,
    pbData: [*c]BYTE = null,
    cUnusedBits: DWORD = 0,
};

pub const CRYPT_BIT_BLOB = struct__CRYPT_BIT_BLOB;

pub const struct__CRYPT_ALGORITHM_IDENTIFIER = extern struct {
    pszObjId: LPSTR = null,
    Parameters: CRYPT_OBJID_BLOB = @import("std").mem.zeroes(CRYPT_OBJID_BLOB),
};

pub const CRYPT_ALGORITHM_IDENTIFIER = struct__CRYPT_ALGORITHM_IDENTIFIER;

pub const struct__CERT_EXTENSION = extern struct {
    pszObjId: LPSTR = null,
    fCritical: WINBOOL = 0,
    Value: CRYPT_OBJID_BLOB = @import("std").mem.zeroes(CRYPT_OBJID_BLOB),
};

pub const PCERT_EXTENSION = [*c]struct__CERT_EXTENSION;

pub const struct__CERT_PUBLIC_KEY_INFO = extern struct {
    Algorithm: CRYPT_ALGORITHM_IDENTIFIER = @import("std").mem.zeroes(CRYPT_ALGORITHM_IDENTIFIER),
    PublicKey: CRYPT_BIT_BLOB = @import("std").mem.zeroes(CRYPT_BIT_BLOB),
};

pub const CERT_PUBLIC_KEY_INFO = struct__CERT_PUBLIC_KEY_INFO;

pub const PCERT_PUBLIC_KEY_INFO = [*c]struct__CERT_PUBLIC_KEY_INFO;

pub const struct__CERT_INFO = extern struct {
    dwVersion: DWORD = 0,
    SerialNumber: CRYPT_INTEGER_BLOB = @import("std").mem.zeroes(CRYPT_INTEGER_BLOB),
    SignatureAlgorithm: CRYPT_ALGORITHM_IDENTIFIER = @import("std").mem.zeroes(CRYPT_ALGORITHM_IDENTIFIER),
    Issuer: CERT_NAME_BLOB = @import("std").mem.zeroes(CERT_NAME_BLOB),
    NotBefore: FILETIME = @import("std").mem.zeroes(FILETIME),
    NotAfter: FILETIME = @import("std").mem.zeroes(FILETIME),
    Subject: CERT_NAME_BLOB = @import("std").mem.zeroes(CERT_NAME_BLOB),
    SubjectPublicKeyInfo: CERT_PUBLIC_KEY_INFO = @import("std").mem.zeroes(CERT_PUBLIC_KEY_INFO),
    IssuerUniqueId: CRYPT_BIT_BLOB = @import("std").mem.zeroes(CRYPT_BIT_BLOB),
    SubjectUniqueId: CRYPT_BIT_BLOB = @import("std").mem.zeroes(CRYPT_BIT_BLOB),
    cExtension: DWORD = 0,
    rgExtension: PCERT_EXTENSION = null,
};

pub const PCERT_INFO = [*c]struct__CERT_INFO;

pub const HCERTSTORE = ?*anyopaque;

pub const struct__CERT_CONTEXT = extern struct {
    dwCertEncodingType: DWORD = 0,
    pbCertEncoded: [*c]BYTE = null,
    cbCertEncoded: DWORD = 0,
    pCertInfo: PCERT_INFO = null,
    hCertStore: HCERTSTORE = null,
};

pub const CERT_CONTEXT = struct__CERT_CONTEXT;

pub const PCCERT_CONTEXT = [*c]const CERT_CONTEXT;

pub const struct__CRYPT_KEY_PROV_PARAM = extern struct {
    dwParam: DWORD = 0,
    pbData: [*c]BYTE = null,
    cbData: DWORD = 0,
    dwFlags: DWORD = 0,
};

pub const PCRYPT_KEY_PROV_PARAM = [*c]struct__CRYPT_KEY_PROV_PARAM;

pub const struct__CRYPT_KEY_PROV_INFO = extern struct {
    pwszContainerName: LPWSTR = null,
    pwszProvName: LPWSTR = null,
    dwProvType: DWORD = 0,
    dwFlags: DWORD = 0,
    cProvParam: DWORD = 0,
    rgProvParam: PCRYPT_KEY_PROV_PARAM = null,
    dwKeySpec: DWORD = 0,
};

pub const CRYPT_KEY_PROV_INFO = struct__CRYPT_KEY_PROV_INFO;

pub extern fn CertOpenStore(lpszStoreProvider: LPCSTR, dwEncodingType: DWORD, hCryptProv: HCRYPTPROV_LEGACY, dwFlags: DWORD, pvPara: ?*const anyopaque) callconv(.winapi) HCERTSTORE;

pub extern fn CertCloseStore(hCertStore: HCERTSTORE, dwFlags: DWORD) callconv(.winapi) WINBOOL;

pub extern fn CertFreeCertificateContext(pCertContext: PCCERT_CONTEXT) callconv(.winapi) WINBOOL;

pub extern fn CertSetCertificateContextProperty(pCertContext: PCCERT_CONTEXT, dwPropId: DWORD, dwFlags: DWORD, pvData: ?*const anyopaque) callconv(.winapi) WINBOOL;

pub extern fn CertAddEncodedCertificateToStore(hCertStore: HCERTSTORE, dwCertEncodingType: DWORD, pbCertEncoded: [*c]const BYTE, cbCertEncoded: DWORD, dwAddDisposition: DWORD, ppCertContext: [*c]PCCERT_CONTEXT) callconv(.winapi) WINBOOL;

pub extern fn CryptImportPublicKeyInfoEx2(dwCertEncodingType: DWORD, pInfo: PCERT_PUBLIC_KEY_INFO, dwFlags: DWORD, pvAuxInfo: ?*anyopaque, phKey: [*c]BCRYPT_KEY_HANDLE) callconv(.winapi) WINBOOL;

pub const struct__SecPkgContext_ConnectionInfo = extern struct {
    dwProtocol: DWORD = 0,
    aiCipher: ALG_ID = 0,
    dwCipherStrength: DWORD = 0,
    aiHash: ALG_ID = 0,
    dwHashStrength: DWORD = 0,
    aiExch: ALG_ID = 0,
    dwExchStrength: DWORD = 0,
};

pub const SecPkgContext_ConnectionInfo = struct__SecPkgContext_ConnectionInfo;

pub const struct__HMAPPER = opaque {};

pub const enum__eTlsAlgorithmUsage = c_uint;

pub const eTlsAlgorithmUsage = enum__eTlsAlgorithmUsage;

pub const struct__CRYPTO_SETTINGS = extern struct {
    eAlgorithmUsage: eTlsAlgorithmUsage = @import("std").mem.zeroes(eTlsAlgorithmUsage),
    strCngAlgId: UNICODE_STRING = @import("std").mem.zeroes(UNICODE_STRING),
    cChainingModes: DWORD = 0,
    rgstrChainingModes: PUNICODE_STRING = null,
    dwMinBitLength: DWORD = 0,
    dwMaxBitLength: DWORD = 0,
};

pub const PCRYPTO_SETTINGS = [*c]struct__CRYPTO_SETTINGS;

pub const struct__TLS_PARAMETERS = extern struct {
    cAlpnIds: DWORD = 0,
    rgstrAlpnIds: PUNICODE_STRING = null,
    grbitDisabledProtocols: DWORD = 0,
    cDisabledCrypto: DWORD = 0,
    pDisabledCrypto: PCRYPTO_SETTINGS = null,
    dwFlags: DWORD = 0,
};

pub const TLS_PARAMETERS = struct__TLS_PARAMETERS;

pub const PTLS_PARAMETERS = [*c]struct__TLS_PARAMETERS;

pub const struct__SCH_CREDENTIALS = extern struct {
    dwVersion: DWORD = 0,
    dwCredFormat: DWORD = 0,
    cCreds: DWORD = 0,
    paCred: [*c]PCCERT_CONTEXT = null,
    hRootStore: HCERTSTORE = null,
    cMappers: DWORD = 0,
    aphMappers: [*c]?*struct__HMAPPER = null,
    dwSessionLifespan: DWORD = 0,
    dwFlags: DWORD = 0,
    cTlsParameters: DWORD = 0,
    pTlsParameters: PTLS_PARAMETERS = null,
};

pub const SCH_CREDENTIALS = struct__SCH_CREDENTIALS;

pub const WPK_FIONBIO: c_int = -2147195266;

pub const GENERIC_READ: DWORD = 0x80000000;

pub const FILE_READ_ATTRIBUTES = @as(c_int, 0x0080);

pub const FILE_SHARE_READ = @as(c_int, 0x00000001);

pub const FILE_SHARE_WRITE = @as(c_int, 0x00000002);

pub const FILE_SHARE_DELETE = @as(c_int, 0x00000004);

pub const FILE_ATTRIBUTE_DIRECTORY = @as(c_int, 0x00000010);

pub const FILE_ATTRIBUTE_REPARSE_POINT = @as(c_int, 0x00000400);

pub const OPEN_EXISTING = @as(c_int, 3);

pub const INVALID_HANDLE_VALUE = @as(HANDLE, @ptrFromInt(~@as(usize, 0)));

pub const FILE_FLAG_SEQUENTIAL_SCAN = @as(c_int, 0x8000000);

pub const FILE_FLAG_BACKUP_SEMANTICS = @as(c_int, 0x2000000);

pub const FILE_FLAG_OPEN_REPARSE_POINT = @as(c_int, 0x200000);

pub const VOLUME_NAME_DOS = @as(c_int, 0x0);

pub const FILE_NAME_NORMALIZED = @as(c_int, 0x0);

pub const FILE_TYPE_DISK = @as(c_int, 0x1);

pub const INFINITE = @as(c_uint, 0xffffffff);

pub const HANDLE_FLAG_INHERIT = @as(c_int, 0x1);

pub const ERROR_FILE_NOT_FOUND = @as(c_long, 2);

pub const ERROR_INVALID_DATA = @as(c_long, 13);

pub const ERROR_INVALID_PARAMETER = @as(c_long, 87);

pub const ERROR_INVALID_NAME = @as(c_long, 123);

pub const ERROR_DIRECTORY = @as(c_long, 267);

pub const ERROR_OPERATION_ABORTED = @as(c_long, 995);

pub const ERROR_IO_PENDING = @as(c_long, 997);

pub const WSABASEERR = @as(c_int, 10000);

pub const WSAEINVAL = WSABASEERR + @as(c_int, 22);

pub const WSAEINPROGRESS = WSABASEERR + @as(c_int, 36);

pub const WSAEADDRNOTAVAIL = WSABASEERR + @as(c_int, 49);

pub const INVALID_SOCKET = ~@as(SOCKET, 0);

pub const IOC_OUT = @as(c_int, 0x40000000);

pub const IOC_IN = @as(c_uint, 0x80000000);

pub const IOC_INOUT = IOC_IN | IOC_OUT;

pub const IPPROTO_TCP = @as(c_int, 6);

pub const SOCK_STREAM = @as(c_int, 1);

pub const SO_REUSEADDR = @as(c_int, 0x0004);

pub const SO_EXCLUSIVEADDRUSE = ~SO_REUSEADDR;

pub const TCP_NODELAY = @as(c_int, 0x0001);

pub const AF_UNSPEC = @as(c_int, 0);

pub const AF_INET = @as(c_int, 2);

pub const AF_INET6 = @as(c_int, 23);

pub const SOL_SOCKET = @as(c_int, 0xffff);

pub const SOMAXCONN = @as(c_int, 0x7fffffff);

pub const WSA_IO_PENDING = ERROR_IO_PENDING;

pub const SD_SEND = @as(c_int, 0x01);

pub const WSA_FLAG_OVERLAPPED = @as(c_int, 0x01);

pub const WSA_FLAG_NO_HANDLE_INHERIT = @as(c_int, 0x80);

pub const IOC_WS2 = @as(c_int, 0x08000000);

pub const SIO_GET_EXTENSION_FUNCTION_POINTER: DWORD = IOC_INOUT | IOC_WS2 | 6;

pub const SO_UPDATE_ACCEPT_CONTEXT = @as(c_int, 0x700B);

pub const SECBUFFER_VERSION = @as(c_int, 0);

pub const SECBUFFER_EMPTY = @as(c_int, 0);

pub const SECBUFFER_DATA = @as(c_int, 1);

pub const SECBUFFER_TOKEN = @as(c_int, 2);

pub const SECBUFFER_EXTRA = @as(c_int, 5);

pub const SECBUFFER_STREAM_TRAILER = @as(c_int, 6);

pub const SECBUFFER_STREAM_HEADER = @as(c_int, 7);

pub const SECBUFFER_APPLICATION_PROTOCOLS = @as(c_int, 18);

pub const SECBUFFER_ATTRMASK = @as(c_uint, 0xF0000000);

pub const SECURITY_NATIVE_DREP = @as(c_int, 0x00000010);

pub const SECPKG_CRED_INBOUND = @as(c_int, 0x00000001);

pub const ASC_REQ_REPLAY_DETECT = @as(c_int, 0x00000004);

pub const ASC_REQ_SEQUENCE_DETECT = @as(c_int, 0x00000008);

pub const ASC_REQ_CONFIDENTIALITY = @as(c_int, 0x00000010);

pub const ASC_REQ_EXTENDED_ERROR = @as(c_int, 0x00008000);

pub const ASC_REQ_STREAM = @as(c_int, 0x00010000);

pub const SECPKG_ATTR_STREAM_SIZES = @as(c_int, 4);

pub const SECPKG_ATTR_APPLICATION_PROTOCOL = @as(c_int, 35);

pub const BCRYPT_USE_SYSTEM_PREFERRED_RNG = @as(c_int, 0x00000002);

pub const NCRYPTBUFFER_VERSION = @as(c_int, 0);

pub const NCRYPTBUFFER_PKCS_KEY_NAME = @as(c_int, 45);

pub const NCRYPT_SILENT_FLAG = @as(c_int, 0x40);

pub const X509_ASN_ENCODING = @as(c_int, 0x1);

pub const CERT_KEY_PROV_INFO_PROP_ID = @as(c_int, 2);

pub const CERT_STORE_CREATE_NEW_FLAG = @as(c_int, 0x2000);

pub const CERT_STORE_ADD_USE_EXISTING = @as(c_int, 2);

pub const SECPKG_ATTR_CONNECTION_INFO = @as(c_int, 0x5a);

pub const SCH_USE_STRONG_CRYPTO = @as(c_int, 0x00400000);

pub const SCHANNEL_SHUTDOWN = @as(c_int, 1);

pub const SP_PROT_SSL2_SERVER = @as(c_int, 0x00000004);

pub const SP_PROT_SSL3_SERVER = @as(c_int, 0x00000010);

pub const SP_PROT_TLS1_SERVER = @as(c_int, 0x00000040);

pub const SP_PROT_TLS1_0_SERVER = SP_PROT_TLS1_SERVER;

pub const SP_PROT_TLS1_1_SERVER = @as(c_int, 0x00000100);

pub const SP_PROT_TLS1_2_SERVER = @as(c_int, 0x00000400);

pub const addrinfo = struct_addrinfo;
