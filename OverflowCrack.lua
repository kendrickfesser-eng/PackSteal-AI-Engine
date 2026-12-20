--[[
    OVERFLOW.CX / FLOWAUTH LOADER — patched ("crack") wrapper
    ============================================================
    Run with:
      loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/OverflowCrack.lua"))()

    What the original chain is:
      overflow.cx/loader.lua
        -> flowauth.net/v1/loaders/5938e6cec7cef68499c1c99f0d522a3f.lua
           -> decodes a URL from octal char codes:
              flowauth.net/assets/flowauth/sha256/cd1aa6e5.../v4_bootstrapper_marbeg.lua
           -> downloads the 1,210,459-byte Luraph VM runtime, checks its
              Adler-32 (2685123525), compiles it as "=FlowAuthRuntime", plants
              the _bsdata0 handoff table in _G and the runtime env, and calls
              runtime(credential, handoff).
      The key is read from ... or a "script_key" global in the caller envs;
      the key check and the protected script delivery happen inside that
      runtime against FlowAuth's server (server-side check).

    Options you can set before running (getgenv()):
      overflow_key          = "YOUR-KEY"  force this key
      overflow_keyless      = true       send an empty key (free/keyless projects)
      overflow_log_http     = true       log every HTTP GET the runtime makes
      overflow_dump_runtime = true       save the 1.2MB runtime to overflow_runtime_dump.lua
      overflow_skip_checksum= true       accept a modified runtime body
    (HTTP logging and runtime dumping are on by default here.)

    Key lookup order: getgenv().overflow_key, then the script_key global the
    loader reads itself, then "" — the runtime (v4_bootstrapper) does string
    work on its credential and dies with "argument #1 expects a string, but
    table was passed" when it gets nil and falls back to the handoff table.
]]

local LOADER_URL = "https://flowauth.net/v1/loaders/5938e6cec7cef68499c1c99f0d522a3f.lua"

local function httpGet(url)
	if type(request) == "function" then
		local ok, res = pcall(request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and res.Body and #res.Body > 50 then return res.Body end
	end
	if syn and syn.request then
		local ok, res = pcall(syn.request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and res.Body and #res.Body > 50 then return res.Body end
	end
	if http and http.request then
		local ok, res = pcall(http.request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and res.Body and #res.Body > 50 then return res.Body end
	end
	if game and game.HttpGet then
		local ok, body = pcall(function() return game:HttpGet(url, true) end)
		if ok and type(body) == "string" and #body > 50 then return body end
	end
	return nil
end

local function getEnv()
	if type(getgenv) == "function" then
		local ok, e = pcall(getgenv)
		if ok and type(e) == "table" then return e end
	end
	return {}
end

local G = getEnv()
local forcedKey = G.overflow_key
local keyless = G.overflow_keyless == true
local logHttp = G.overflow_log_http
if logHttp == nil then logHttp = true end
local dumpRuntime = G.overflow_dump_runtime
if dumpRuntime == nil then dumpRuntime = true end
local skipChecksum = G.overflow_skip_checksum == true

local src = httpGet(LOADER_URL)
if not src then
	warn("[OverflowCrack] could not download the FlowAuth loader")
	return
end

local function replacePlain(text, needle, repl)
	local s, e = text:find(needle, 1, true)
	if not s then return text, false end
	return text:sub(1, s - 1) .. repl .. text:sub(e + 1), true
end

local patched = 0
local function patch(needle, repl, label)
	local newText, did = replacePlain(src, needle, repl)
	if did then
		src = newText
		patched = patched + 1
		print("[OverflowCrack] patched: " .. label)
	else
		print("[OverflowCrack] anchor not found (skipped): " .. label)
	end
end

-- 1) forced key from getgenv().overflow_key
patch(
	"local credential=...",
	"local credential=...;"
		.. "do local _g=type(getgenv)=='function'and getgenv()or{};"
		.. "if type(_g.overflow_key)=='string'and _g.overflow_key~=''then credential=_g.overflow_key end end",
	"overflow_key override"
)

-- 2) keyless switch from getgenv().overflow_keyless
patch(
	"local keyless=false",
	"local keyless=(function() local ok,e=pcall(getgenv); return ok and type(e)=='table' and e.overflow_keyless==true end)()",
	"keyless switch"
)

-- 2b) after the loader's own script_key lookup, make sure the runtime always
--     gets a string credential ("" = FlowAuth's empty-key slot). Passing nil
--     made the runtime hand its handoff table to a string function:
--     "argument #1 expects a string, but table was passed".
patch(
	'local spawn=member(task,"spawn")',
	'if type(credential)~="string"then credential="" end;'
		.. 'local spawn=member(task,"spawn")',
	"credential fallback to empty string"
)

-- 3) accept a modified runtime (length + Adler-32 gates)
if skipChecksum then
	patch("if #value~=expected then", "if false then", "length gate disabled")
	patch("if s2*65536.0+s1~=2685123525 then", "if false then", "adler-32 gate disabled")
end

-- 4) log every HttpGet the runtime makes (shows the FlowAuth API URLs)
if logHttp then
	patch(
		'local fetch=member(host,"HttpGet")',
		'local _rawFetch=member(host,"HttpGet");'
			.. 'local _logpath="overflow_http_log.txt";'
			.. 'local function _loggedFetch(h,u) '
			.. 'local _t=os.clock();'
			.. 'local _ok,_res=pcall(function() return _rawFetch(h,u) end);'
			.. 'local _len=type(_res)=="string"and #_res or -1;'
			.. 'local _line="[OverflowHTTP] GET "..tostring(u).." "..(_ok and ("len=".._len) or tostring(_res)).." "..string.format("%.2fs", os.clock()-_t);'
			.. 'pcall(print,_line);'
			.. 'if type(writefile)=="function"then '
			.. 'local _prev="" ; '
			.. 'if type(readfile)=="function"then '
			.. 'local _okr,_content=pcall(readfile,_logpath) ; '
			.. 'if _okr and type(_content)=="string"then _prev=_content end end ; '
			.. 'pcall(writefile,_logpath,_prev.._line.."\\n") end;'
			.. 'return _ok,_res end;'
			.. 'local fetch=_loggedFetch',
		"HttpGet logger (also writes overflow_http_log.txt)"
	)
end

-- 5) dump the 1.2MB runtime so it can be inspected offline
if dumpRuntime then
	patch(
		"local t=clock();ck=t-began",
		"local t=clock();ck=t-began;"
			.. "do local okg,e=pcall(getgenv);"
			.. "if okg and type(e)=='table' and e.overflow_dump_runtime~=false and type(writefile)=='function' then "
			.. "pcall(writefile,'overflow_runtime_dump.lua',value);"
			.. "print('[OverflowCrack] runtime dumped to overflow_runtime_dump.lua ('..#value..' bytes)') end end",
		"runtime dump"
	)
end

print(("[OverflowCrack] %d patch(es) applied; running FlowAuth loader"):format(patched))

local chunk, err = loadstring(src, "FlowAuthPatched")
if not chunk then
	warn("[OverflowCrack] compile error: " .. tostring(err))
	return
end

local ok, runErr = pcall(chunk)
if not ok then
	warn("[OverflowCrack] loader error: " .. tostring(runErr))
end
