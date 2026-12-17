-- The comments on one file, for other programs:
--   nvim --headless --clean -l scripts/review.lua export <file>   JSON on stdout
--   nvim --headless --clean -l scripts/review.lua clear <file>    count on stdout
-- The state folder is $POSTILLA_STATE_DIR, or stdpath("state")/postilla.
local here = vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(debug.getinfo(1, "S").source:sub(2))))
vim.opt.rtp:prepend(here)

local cli = require("postilla.cli")
local command, path = arg[1], arg[2]
local state_root = os.getenv("POSTILLA_STATE_DIR")
if not state_root or state_root == "" then
	state_root = vim.fs.joinpath(vim.fn.stdpath("state"), "postilla")
end

local function out(text)
	io.stdout:write(text, "\n")
end

if command == "export" and path then
	local found = cli.export(path, state_root)
	out(#found == 0 and "[]" or vim.json.encode(found))
elseif command == "clear" and path then
	out(tostring(cli.clear(path, state_root)))
else
	io.stderr:write("usage: nvim --headless --clean -l scripts/review.lua export|clear <file>\n")
	os.exit(2)
end
