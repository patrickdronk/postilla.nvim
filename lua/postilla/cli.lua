-- Reading and clearing the comments on one file from outside Neovim, for
-- other programs such as an agent that waits for a review. It reads the
-- session files of every project, so it finds a file's comments whatever
-- folder the review was started from. scripts/review.lua is the command.
local storage = require("postilla.storage")

local M = {}

local function real_path(path)
	local normalized = vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))
	return vim.uv.fs_realpath(normalized) or normalized
end

local function read_json(path)
	local ok, lines = pcall(vim.fn.readfile, path)
	if not ok then
		return nil
	end
	local decoded, data = pcall(vim.json.decode, table.concat(lines, "\n"))
	if not decoded or type(data) ~= "table" then
		return nil
	end
	return data
end

local function session_paths(state_root)
	return vim.fn.glob(vim.fs.joinpath(state_root, "projects", "*", "session.json"), false, true)
end

local function is_about(comment, target)
	if type(comment.root) ~= "string" or type(comment.file) ~= "string" or comment.file == "" then
		return false
	end
	return real_path(vim.fs.joinpath(comment.root, comment.file)) == target
end

--- The comments on the file at path, oldest line first. Each is
--- { id, start_line, end_line, lines, comment }, where lines is the text of
--- the commented lines as the file is now.
function M.export(path, state_root)
	local target = real_path(path)
	local file_lines = vim.fn.filereadable(target) == 1 and vim.fn.readfile(target) or {}
	local found = {}

	for _, session_path in ipairs(session_paths(state_root)) do
		local data = read_json(session_path)
		for _, comment in ipairs(data and data.comments or {}) do
			if is_about(comment, target) and type(comment.start_line) == "number" then
				local start_line = comment.start_line
				local end_line = comment.end_line or start_line
				table.insert(found, {
					id = comment.id,
					start_line = start_line,
					end_line = end_line,
					lines = vim.list_slice(file_lines, start_line, end_line),
					comment = comment.comment,
				})
			end
		end
	end

	table.sort(found, function(a, b)
		return a.start_line < b.start_line
	end)
	return found
end

--- Remove the comments on the file at path from every session. A session
--- left without comments and without a diff review is removed. Returns how
--- many comments were removed.
function M.clear(path, state_root)
	local target = real_path(path)
	local removed = 0

	for _, session_path in ipairs(session_paths(state_root)) do
		local data = read_json(session_path)
		if data and type(data.comments) == "table" then
			local kept = {}
			for _, comment in ipairs(data.comments) do
				if is_about(comment, target) then
					removed = removed + 1
				else
					table.insert(kept, comment)
				end
			end

			if #kept ~= #data.comments then
				if #kept == 0 and not data.review then
					vim.fn.delete(session_path)
				else
					data.comments = kept
					storage.write_json(session_path, data)
				end
			end
		end
	end

	return removed
end

return M
