local config = {
	debug = false, -- show debug prints
	delay = 0.5, -- dump delay
	type = "module", -- module/local script type
}

assert(type(config.debug) == "boolean", "decompiler: debug must be true or false")
assert(type(config.delay) == "number" and config.delay >= 0 and config.delay < math.huge,
	"decompiler: delay must be a finite, non-negative number")
assert(config.type == "module" or config.type == "local", 'decompiler: type must be "module" or "local"')

local api = {
	decompile = decompile,
	writefile = writefile,
	isfile = isfile,
	isfolder = isfolder,
	makefolder = makefolder,
}

for _, name in ipairs({ "decompile", "writefile", "isfile", "isfolder", "makefolder" }) do
	assert(type(api[name]) == "function", "decompiler: injector does not provide " .. name)
end

local className = config.type == "module" and "ModuleScript" or "LocalScript"
local scripts, seen = {}, {}
local snames = {
	"Workspace", "Players", "Lighting", "ReplicatedFirst",
	"ReplicatedStorage", "StarterGui", "StarterPack", "StarterPlayer",
}

local function collectScripts(instances)
	for _, instance in pairs(instances) do
		if typeof(instance) ~= "Instance" or seen[instance] then continue end
		seen[instance] = true
		if instance:IsA(className) then
			scripts[#scripts + 1] = instance
		end
	end
end

local function collectServiceScripts(serviceName)
	local ok, instances = pcall(function()
		return game:GetService(serviceName):GetDescendants()
	end)
	if ok then
		collectScripts(instances)
	elseif config.debug then
		warn("decompiler: " .. serviceName .. ": " .. tostring(instances))
	end
end

for _, serviceName in ipairs(snames) do
	collectServiceScripts(serviceName)
end

print(("decompiler: found %d"):format(#scripts))

local placeFolder = "decompiler/place-" .. tostring(game.PlaceId)
for _, folder in ipairs({ "decompiler", placeFolder, placeFolder .. "/module", placeFolder .. "/local" }) do
	if not api.isfolder(folder) then
		api.makefolder(folder)
	end
	assert(api.isfolder(folder), "decompiler: could not create folder " .. folder)
end

local outputFolder = placeFolder .. "/" .. config.type
local random = Random.new()
local characters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
local length = 6
local maxbytes = 120
local attempts = 100

local function sanitizeFilename(name)
	name = name:gsub('[%z\1-\31<>:"/\\|?*]', "_"):gsub("[%. ]+$", "")
	if #name > maxbytes then
		local boundary = utf8.offset(name, 0, maxbytes + 1)
		name = name:sub(1, boundary - 1)
	end
	return name ~= "" and name or "script"
end

local function createFilePath(name)
	name = sanitizeFilename(name)
	for _ = 1, attempts do
		local suffix = {}
		for index = 1, length do
			local position = random:NextInteger(1, #characters)
			suffix[index] = characters:sub(position, position)
		end
		local path = outputFolder .. "/" .. name .. "-" .. table.concat(suffix) .. ".lua"
		if not api.isfile(path) and not api.isfolder(path) then
			return path
		end
	end
	error("decompiler: could not generate a unique filename")
end

local function findCommentEnd(source, start)
	local lineEnd = source:find("\n", start, true) or #source + 1
	local line = source:sub(start, lineEnd - 1)
	if not line:match("^%s*%-%-") then return end
	local equals, afterOpen = line:match("^%s*%-%-%[(=*)%[()")
	if not equals then return lineEnd + 1, 1 end

	local _, closing = source:find("]" .. equals .. "]", start + afterOpen - 1, true)
	if not closing then return end
	lineEnd = source:find("\n", closing + 1, true) or #source + 1
	if source:sub(closing + 1, lineEnd - 1):find("%S") then return end
	local _, lineCount = source:sub(start, lineEnd - 1):gsub("\n", "")
	return lineEnd + 1, lineCount + 1
end

local function stripHeader(source)
	source = source:gsub("^\239\187\191", ""):gsub("\r\n", "\n"):gsub("\r", "\n")
	local cursor, linesRemoved = 1, 0
	while linesRemoved < 2 do
		local nextLine, lineCount = findCommentEnd(source, cursor)
		if not nextLine or linesRemoved + lineCount > 2 then break end
		cursor = nextLine
		linesRemoved = linesRemoved + lineCount
	end
	return source:sub(cursor)
end

local function dumpScript(instance)
	local name = "<unavailable>"
	local ok, reason = pcall(function()
		name = instance.Name
		local originalPath = instance:GetFullName():gsub("[\r\n]", " ")
		local source = api.decompile(instance)
		assert(type(source) == "string" and source:find("%S"), "decompile returned no source")

		local path = createFilePath(name)
		local contents = "-- " .. originalPath .. " - " .. config.type .. "\n" .. stripHeader(source)
		api.writefile(path, contents)
		assert(api.isfile(path), "file was not created: " .. path)
	end)
	return ok, name, reason
end

local successful, failed = 0, 0

for index, instance in ipairs(scripts) do
	local ok, name, reason = dumpScript(instance)
	if ok then
		successful = successful + 1
	else
		failed = failed + 1
	end

	if config.debug then
		print(("decompiler: %s %s"):format(name, ok and "suscefull" or "failed"))
		if not ok then warn("decompiler: " .. tostring(reason)) end
	end

	if index < #scripts then
		task.wait(config.delay)
	end
end

print(("decompiler: %d suscefull, %d failed"):format(successful, failed))
