-- LuauStrip.lua — converts Luau-only syntax into plain Lua 5.1-compatible
-- source so executors without a full Luau parser (e.g. Delta) can loadstring
-- the PackAI modules. Pure plain-Lua implementation: runs under Lua 5.1,
-- Lua 5.4, Luau and any Roblox executor.
--
-- What it removes/rewrites:
--   * type annotations      local x: T = ...      ->  local x = ...
--   * function signatures   f(a: T): R            ->  f(a)
--   * casts                 expr :: T / expr as T ->  expr
--   * type definitions      export type X = {...} ->  (removed)
--   * compound assignment   x += y                ->  x = x + (y)
-- Strings and comments are skipped, so keywords inside them are untouched.

local LuauStrip = {}

local function isIdent(c)
	return c:match("[%w_]") ~= nil
end

local function sub(s, a, b)
	return s:sub(a, b)
end

-- Consume a balanced bracket sequence starting at s[i] (one of { ( [ <).
-- Returns the index just after the matching close.
local function readBalanced(s, i)
	local open = sub(s, i, i)
	local close = open == "{" and "}" or open == "(" and ")" or open == "[" and "]" or ">"
	local n = #s
	local depth = 0
	while i <= n do
		local c = sub(s, i, i)
		if c == '"' or c == "'" then
			local q = c
			i = i + 1
			while i <= n do
				if sub(s, i, i) == "\\" then
					i = i + 2
				else
					if sub(s, i, i) == q then i = i + 1 break end
					i = i + 1
				end
			end
		elseif c == open and open ~= ">" then
			depth = depth + 1
			i = i + 1
		elseif c == close then
			depth = depth - 1
			i = i + 1
			if depth == 0 then return i end
		else
			i = i + 1
		end
	end
	return i
end

-- Consume a string literal starting at s[i] (quote char). Returns index after.
local function readString(s, i)
	local q = sub(s, i, i)
	local n = #s
	i = i + 1
	while i <= n do
		if sub(s, i, i) == "\\" then
			i = i + 2
		else
			if sub(s, i, i) == q then return i + 1 end
			i = i + 1
		end
	end
	return i
end

-- Consume a type expression starting at index i. Returns index just after it.
-- Handles: identifiers, dots, ?, {table types}, (fn types), generics <T>,
-- "literal" types, -> and | & unions.
local function readType(s, i)
	local n = #s
	local last = i - 1 -- index of last consumed char
	while i <= n do
		local c = sub(s, i, i)
		if c == " " or c == "\t" then
			local j = i + 1
			while j <= n and (sub(s, j, j) == " " or sub(s, j, j) == "\t") do j = j + 1 end
			local nc = j <= n and sub(s, j, j) or ""
			if nc:match("[%w_%.%?%{%(%<%|&%-]") then
				i = j
			else
				break
			end
		elseif c == "-" and sub(s, i + 1, i + 1) == ">" then
			i = i + 2
			last = i - 1
		elseif c:match("[%w_%.%?|%&]") then
			i = i + 1
			last = i - 1
		elseif c == "{" or c == "(" or c == "<" then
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

-- Strip ": type" from one function parameter segment (text between commas).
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
	return i == 1 or not isIdent(sub(src, i - 1, i - 1))
end

function LuauStrip.strip(src)
	-- 1) compound assignment -> plain assignment (whole-line rewrite, RHS
	--    parenthesized so things like `x += y and 1 or 0` keep their meaning)
	src = src:gsub("([^\n]*%+=)[^\n]*", function(line)
		local indent, lv, rhs = line:match("^([%s]*)([%w_%.]+)%s*%+=(.*)$")
		if not lv then return line end
		return indent .. lv .. " = " .. lv .. " + (" .. rhs .. ")"
	end)

	local n = #src
	local out = {}
	local i = 1

	local function add(text) out[#out + 1] = text end
	local function addSpaces(from, to)
		for j = from, to do
			local c = sub(src, j, j)
			if c == "\n" then add("\n") else add(" ") end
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
			local j
			if sub(src, i + 2, i + 3) == "[[" then
				local closeIdx = src:find("]]", i + 4, true)
				j = closeIdx and (closeIdx + 1) or n
			else
				local nl = src:find("\n", i, true)
				j = nl and nl or n
			end
			add(sub(src, i, j))
			i = j + 1

		elseif two == "::" then
			addSpaces(i, i + 1)
			i = readType(src, i + 2)

		elseif boundaryBefore(src, i) and sub(src, i, i + 1) == "as"
			and not isIdent(sub(src, i + 2, i + 2)) then
			addSpaces(i, i + 1)
			i = readType(src, i + 2)

		elseif boundaryBefore(src, i) and sub(src, i, i + 5) == "export" then
			local j = i + 6
			while j <= n and sub(src, j, j) == " " do j = j + 1 end
			local isTypeDecl = sub(src, j, j + 3) == "type" and not isIdent(sub(src, j + 4, j + 4))
			if isTypeDecl then
				local k = j + 4
				while k <= n and sub(src, k, k) == " " do k = k + 1 end
				while k <= n and isIdent(sub(src, k, k)) do k = k + 1 end
				while k <= n and (sub(src, k, k) == " " or sub(src, k, k) == "\t") do k = k + 1 end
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
			and not isIdent(sub(src, i + 5, i + 5)) then
			add("local")
			i = i + 5
			-- name list: idents / commas / spaces; strip ": type" after each
			while i <= n do
				local ch = sub(src, i, i)
				if ch == " " or ch == "\t" or ch == "," then
					add(ch)
					i = i + 1
				elseif isIdent(ch) then
					if sub(src, i, i + 8) == "function" and not isIdent(sub(src, i + 9, i + 9)) then
						break -- let the main loop handle `local function f(...)` signature
					end
					local j = i
					while j <= n and isIdent(sub(src, j, j)) do j = j + 1 end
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
			and not isIdent(sub(src, i + 8, i + 8)) then
			add("function")
			i = i + 8
			-- copy optional name up to '(' (stop at newline as a safety valve)
			while i <= n and sub(src, i, i) ~= "(" and sub(src, i, i) ~= "\n" do
				add(sub(src, i, i))
				i = i + 1
			end
			if sub(src, i, i) == "(" then
				local closeIdx = readBalanced(src, i) -- index just after ')'
				local close = closeIdx - 1            -- index of ')'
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
				while k <= n and (sub(src, k, k) == " " or sub(src, k, k) == "\t") do k = k + 1 end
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
