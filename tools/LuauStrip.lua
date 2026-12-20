-- LuauStrip.lua — converts Luau-only syntax into plain Lua 5.1-compatible
-- source so executors without a full Luau parser (e.g. Delta) can loadstring
-- the PackAI modules. Pure plain-Lua implementation: runs under Lua 5.1,
-- Lua 5.4, Luau and any Roblox executor.
--
-- What it removes/rewrites (strings and comments are always skipped):
--   * local type annotations        local x: T = v        -> local x = v
--   * function signatures           f(a: T, b: U): R      -> f(a, b)
--   * casts                         expr :: T, expr as T  -> expr
--   * type definitions              export type X = {...}  -> (blank)
--   * compound assignment           x += y, x -= y, x /= y, x *= y,
--                                   x //= y, x %= y, x ^= y, x ..= y
--                                   -> x = x + (y), ...  (anywhere in a line)

local LuauStrip = {}

local function isIdentChar(c)
	return c ~= nil and c:match("[%w_]") ~= nil
end

local function sub(s, a, b)
	return s:sub(a, b)
end

-- Returns the index just after the string literal that starts at s[i].
local function readString(s, i)
	local q = sub(s, i, i)
	local n = #s
	i = i + 1
	while i <= n do
		local c = sub(s, i, i)
		if c == "\\" then
			i = i + 2
		elseif c == q then
			return i + 1
		else
			i = i + 1
		end
	end
	return i
end

-- Consumes a balanced bracket group starting at s[i] (one of { ( [ <).
-- Skips strings and comments. Returns the index just after the matching close.
local function readBalanced(s, i)
	local open = sub(s, i, i)
	local close
	if open == "{" then
		close = "}"
	elseif open == "(" then
		close = ")"
	elseif open == "[" then
		close = "]"
	else
		close = ">"
	end
	local n = #s
	local depth = 0
	while i <= n do
		local c = sub(s, i, i)
		if c == '"' or c == "'" then
			i = readString(s, i)
		elseif c == "-" and sub(s, i + 1, i + 1) == "-" then
			local nl = s:find("\n", i, true)
			i = nl or (n + 1)
		elseif c == open and open ~= ">" then
			depth = depth + 1
			i = i + 1
		elseif c == close then
			if open == "<" and depth >= 2 and sub(s, i + 1, i + 1) == ">" then
				depth = depth - 2
				i = i + 2
			else
				depth = depth - 1
				i = i + 1
			end
			if depth <= 0 then return i end
		else
			i = i + 1
		end
	end
	return i
end

-- Consumes a type expression starting at index i. Returns the index just
-- after it. Handles: identifiers, dots, ?, {...}, (...), <...>, [...],
-- "literal" and 'literal' types, unions |, intersections &, arrows ->.
local function readType(s, i)
	local n = #s
	local last = i - 1
	while i <= n do
		local c = sub(s, i, i)
		if c == " " or c == "\t" then
			local j = i
			while j <= n and (sub(s, j, j) == " " or sub(s, j, j) == "\t") do
				j = j + 1
			end
			local nc = j <= n and sub(s, j, j) or ""
			if nc ~= "" and nc:match("[%w_%.%?%{%(<|&%-%\"']") then
				i = j
			else
				break
			end
		elseif c == "-" and sub(s, i + 1, i + 1) == ">" then
			i = i + 2
			last = i - 1
		elseif c:match("[%w_%.%?|&]") then
			i = i + 1
			last = i - 1
		elseif c == "{" or c == "(" or c == "<" or c == "[" then
			i = readBalanced(s, i)
			last = i - 1
		elseif c == '"' or c == "'" then
			i = readString(s, i)
			last = i - 1
		else
			break
		end
	end
	return last + 1
end

-- Strips ": Type" from the function parameter text src[a..b].
local function stripParamSegment(src, a, b)
	local j = a
	while j <= b do
		local c = sub(src, j, j)
		if c == '"' or c == "'" then
			j = readString(src, j)
		elseif c == ":" then
			return sub(src, a, j - 1)
		else
			j = j + 1
		end
	end
	return sub(src, a, b)
end

local function boundaryBefore(src, i)
	return i == 1 or not isIdentChar(sub(src, i - 1, i - 1))
end

-- ------------------------------------------------------------------
-- compound assignment rewrite: x += y  ->  x = x + (y)
-- Works anywhere (inside single-line if/for blocks too), skips strings and
-- comments, and stops the right-hand side at the end of the statement.
-- ------------------------------------------------------------------
local RHS_STOP_WORDS = {
	["end"] = true, ["else"] = true, ["elseif"] = true, ["until"] = true,
	["then"] = true, ["do"] = true, ["local"] = true, ["return"] = true,
	["function"] = true, ["if"] = true,
}

local function rewriteCompound(src)
	local out = {}
	local n = #src
	local i = 1
	local copied = 1

	local function flush(upto)
		if upto > copied then
			out[#out + 1] = sub(src, copied, upto - 1)
			copied = upto
		end
	end

	while i <= n do
		local c = sub(src, i, i)
		if c == '"' or c == "'" then
			i = readString(src, i)
		elseif c == "-" and sub(src, i + 1, i + 1) == "-" then
			if sub(src, i + 2, i + 3) == "[[" then
				local closeIdx = src:find("]]", i + 4, true)
				i = closeIdx and (closeIdx + 2) or (n + 1)
			else
				local nl = src:find("\n", i, true)
				i = nl or (n + 1)
			end
		else
			local op, opLen = nil, 0
			if sub(src, i, i + 2) == "//=" then
				op, opLen = "//", 3
			elseif sub(src, i, i + 2) == "..=" then
				op, opLen = "..", 3
			elseif sub(src, i, i + 1) == "+=" then
				op, opLen = "+", 2
			elseif sub(src, i, i + 1) == "-=" then
				op, opLen = "-", 2
			elseif sub(src, i, i + 1) == "*=" then
				op, opLen = "*", 2
			elseif sub(src, i, i + 1) == "/=" then
				op, opLen = "/", 2
			elseif sub(src, i, i + 1) == "%=" then
				op, opLen = "%", 2
			elseif sub(src, i, i + 1) == "^=" then
				op, opLen = "^", 2
			end
			if op then
				-- find the lvalue start by scanning backwards
				local lvEnd = i - 1
				while lvEnd >= 1 and (sub(src, lvEnd, lvEnd) == " " or sub(src, lvEnd, lvEnd) == "\t") do
					lvEnd = lvEnd - 1
				end
				local pos = lvEnd
				local scanning = true
				while scanning and pos >= 1 do
					local ch = sub(src, pos, pos)
					if isIdentChar(ch) or ch == "." then
						pos = pos - 1
					elseif ch == "]" then
						local depth = 1
						pos = pos - 1
						while pos >= 1 and depth > 0 do
							local cc = sub(src, pos, pos)
							if cc == "]" then
								depth = depth + 1
							elseif cc == "[" then
								depth = depth - 1
							end
							pos = pos - 1
						end
					else
						scanning = false
					end
				end
				local lvStart = pos + 1
				local lv = sub(src, lvStart, lvEnd)
				-- scan the right-hand side to the end of the statement
				local j = i + opLen
				local rhsStart = j
				local depth = 0
				while j <= n do
					local cc = sub(src, j, j)
					if cc == '"' or cc == "'" then
						j = readString(src, j)
					elseif cc == "-" and sub(src, j + 1, j + 1) == "-" then
						break -- a comment ends the statement
					elseif cc == "(" or cc == "{" or cc == "[" then
						depth = depth + 1
						j = j + 1
					elseif cc == ")" or cc == "}" or cc == "]" then
						if depth == 0 then break end
						depth = depth - 1
						j = j + 1
					elseif depth == 0 and (cc == ";" or cc == "\n" or cc == "\r" or cc == ",") then
						break
					elseif depth == 0 and isIdentChar(cc)
						and (j == rhsStart or not isIdentChar(sub(src, j - 1, j - 1))) then
						local w = sub(src, j, j + 23):match("^[%w_]+")
						if w and RHS_STOP_WORDS[w] then break end
						j = j + #w
					else
						j = j + 1
					end
				end
				local rhs = sub(src, rhsStart, j - 1)
				if #lv > 0 then
					flush(lvStart)
					out[#out + 1] = lv .. " = " .. lv .. " " .. op .. " (" .. rhs .. ")"
					copied = j
					i = j
				else
					i = i + opLen
				end
			else
				i = i + 1
			end
		end
	end
	flush(n + 1)
	return table.concat(out)
end

-- ------------------------------------------------------------------
-- major strip pass
-- ------------------------------------------------------------------
function LuauStrip.strip(src)
	src = rewriteCompound(src)

	local n = #src
	local out = {}
	local i = 1

	local function add(text)
		out[#out + 1] = text
	end
	local function addSpaces(from, to)
		for j = from, to do
			if sub(src, j, j) == "\n" then
				add("\n")
			else
				add(" ")
			end
		end
	end

	while i <= n do
		local c = sub(src, i, i)
		local two = sub(src, i, i + 1)

		if c == '"' or c == "'" then
			local j = readString(src, i)
			add(sub(src, i, j - 1))
			i = j

		elseif two == "--" then
			if sub(src, i + 2, i + 3) == "[[" then
				local closeIdx = src:find("]]", i + 4, true)
				local j = closeIdx and (closeIdx + 1) or n
				add(sub(src, i, j))
				i = j + 1
			else
				local nl = src:find("\n", i, true)
				local j = nl or (n + 1)
				add(sub(src, i, j - 1)) -- keep the newline for the main loop
				i = j
			end

		elseif two == "::" then
			addSpaces(i, i + 1)
			i = readType(src, i + 2)

		elseif boundaryBefore(src, i) and sub(src, i, i + 1) == "as"
			and not isIdentChar(sub(src, i + 2, i + 2)) then
			addSpaces(i, i + 1)
			i = readType(src, i + 2)

		elseif boundaryBefore(src, i) and sub(src, i, i + 5) == "export"
			and not isIdentChar(sub(src, i + 6, i + 6)) then
			local j = i + 6
			while j <= n and (sub(src, j, j) == " " or sub(src, j, j) == "\t") do
				j = j + 1
			end
			local isTypeDecl = sub(src, j, j + 3) == "type" and not isIdentChar(sub(src, j + 4, j + 4))
			if isTypeDecl then
				local k = j + 4
				while k <= n and (sub(src, k, k) == " " or sub(src, k, k) == "\t") do
					k = k + 1
				end
				while k <= n and isIdentChar(sub(src, k, k)) do
					k = k + 1
				end
				while k <= n and (sub(src, k, k) == " " or sub(src, k, k) == "\t") do
					k = k + 1
				end
				if sub(src, k, k) == "=" then
					local after = readType(src, k + 1)
					addSpaces(i, after - 1)
					i = after
				else
					add(c)
					i = i + 1
				end
			else
				add(c)
				i = i + 1
			end

		elseif boundaryBefore(src, i) and sub(src, i, i + 4) == "local"
			and not isIdentChar(sub(src, i + 5, i + 5)) then
			add("local")
			i = i + 5
			-- name list: idents / commas / spaces; strip ": type" after each name
			while i <= n do
				local ch = sub(src, i, i)
				if ch == " " or ch == "\t" or ch == "," then
					add(ch)
					i = i + 1
				elseif isIdentChar(ch) then
					if sub(src, i, i + 7) == "function" and not isIdentChar(sub(src, i + 8, i + 8)) then
						break -- let the main loop handle `local function f(...)`
					end
					local j = i
					while j <= n and isIdentChar(sub(src, j, j)) do
						j = j + 1
					end
					add(sub(src, i, j - 1))
					i = j
				elseif ch == ":" then
					add(" ")
					i = readType(src, i + 1)
				else
					break
				end
			end

		elseif boundaryBefore(src, i) and sub(src, i, i + 7) == "function"
			and not isIdentChar(sub(src, i + 8, i + 8)) then
			add("function")
			i = i + 8
			-- copy optional name up to '(' (stop at newline as a safety valve)
			while i <= n and sub(src, i, i) ~= "(" and sub(src, i, i) ~= "\n" and sub(src, i, i) ~= "<" do
				add(sub(src, i, i))
				i = i + 1
			end
			if sub(src, i, i) == "<" then
				i = readBalanced(src, i) -- drop generic parameters <...>
			end
			if sub(src, i, i) == "(" then
				local closeIdx = readBalanced(src, i) -- index just after ')'
				local close = closeIdx - 1 -- index of ')'
				add("(")
				-- split params on top-level commas; strip annotations per segment
				local j = i + 1
				local segStart = j
				local depth = 0
				while j <= close - 1 do
					local pc = sub(src, j, j)
					if pc == '"' or pc == "'" then
						j = readString(src, j)
					elseif pc == "(" or pc == "{" or pc == "[" then
						depth = depth + 1
						j = j + 1
					elseif pc == ")" or pc == "}" or pc == "]" then
						depth = depth - 1
						j = j + 1
					elseif pc == "," and depth == 0 then
						add(stripParamSegment(src, segStart, j - 1))
						add(",")
						j = j + 1
						segStart = j
					else
						j = j + 1
					end
				end
				add(stripParamSegment(src, segStart, close - 1))
				add(")")
				i = closeIdx
				-- return type after ')'
				local k = i
				while k <= n and (sub(src, k, k) == " " or sub(src, k, k) == "\t") do
					k = k + 1
				end
				if sub(src, k, k) == ":" then
					addSpaces(i, k)
					i = readType(src, k + 1)
				end
			end

		else
			add(c)
			i = i + 1
		end
	end

	return table.concat(out)
end

return LuauStrip
