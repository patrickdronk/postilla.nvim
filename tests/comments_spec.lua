-- Writing comments, and comments following the code they are about.
local h = require("tests.helpers")
local test, assert_equal, assert_true = h.test, h.assert_equal, h.assert_true

local anchors = require("postilla.anchors")
local comment_model = require("postilla.comment")
local location = require("postilla.location")
local postilla = require("postilla")
local text = require("postilla.text")
local ui = require("postilla.ui")

test("tracks line ranges as the buffer changes", function()
	local namespace = vim.api.nvim_create_namespace("postilla-anchor-movement-test")
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "one", "two", "three", "four" })
	local comment = {
		bufnr = bufnr,
		start_line = 2,
		end_line = 3,
	}

	anchors.place(comment, namespace)
	vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { "inserted" })
	assert_true(anchors.sync(comment, namespace))
	assert_equal(3, comment.start_line)
	assert_equal(4, comment.end_line)
end)

test("marks active comments stale when reviewed text changes", function()
	local namespace = vim.api.nvim_create_namespace("postilla-active-stale-test")
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "one", "review me", "three" })
	local comment = {
		bufnr = bufnr,
		start_line = 2,
		target = "review me",
	}

	anchors.place(comment, namespace)
	vim.api.nvim_buf_set_lines(bufnr, 1, 2, false, { "changed" })
	assert_true(anchors.sync(comment, namespace))
	assert_true(comment.stale)

	vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test("relocates saved comments when their target moved", function()
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "intro", "before", "target one", "target two", "after" })
	local comment = {
		bufnr = bufnr,
		start_line = 1,
		end_line = 2,
		target = "target one\ntarget two",
		context_before = { "before" },
		context_after = { "after" },
	}

	assert_true(anchors.resolve(comment))
	assert_equal(3, comment.start_line)
	assert_equal(4, comment.end_line)
	assert_true(not comment.stale)
end)

test("marks saved comments stale when their target cannot be resolved", function()
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "new code" })
	local comment = {
		bufnr = bufnr,
		start_line = 1,
		target = "old code",
	}

	assert_true(not anchors.resolve(comment))
	assert_true(comment.stale)
end)

test("navigates through comments in file and line order", function()
	local comments = {
		{ id = "R3", file = "z.lua", bufnr = 3, start_line = 2 },
		{ id = "R2", file = "a.lua", bufnr = 2, start_line = 8 },
		{ id = "R1", file = "a.lua", bufnr = 2, start_line = 3, end_line = 5 },
	}

	local next_comment = comment_model.pick(comments, { bufnr = 2, file = "a.lua", line = 4 }, 1)
	local previous_comment = comment_model.pick(comments, { bufnr = 2, file = "a.lua", line = 4 }, -1)
	local wrapped_comment = comment_model.pick(comments, { id = "R3", bufnr = 3, file = "z.lua", line = 2 }, 1)

	assert_equal("R2", next_comment.id)
	assert_equal("R3", previous_comment.id)
	assert_equal("R1", wrapped_comment.id)
end)

test("captures a normalized line range with surrounding context", function()
	local original_buf = vim.api.nvim_get_current_buf()
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_set_current_buf(bufnr)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "one", "two", "three", "four", "five", "six" })

	local captured = location.capture(1, 5, 3)

	assert_equal(3, captured.start_line)
	assert_equal(5, captured.end_line)
	assert_equal("three\nfour\nfive", captured.target)
	assert_equal("two", captured.context_before[1])
	assert_equal("six", captured.context_after[1])

	vim.api.nvim_set_current_buf(original_buf)
	vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test("forwards an explicit Ex range to PostillaComment", function()
	local original_comment = postilla.comment
	local captured_start
	local captured_end

	local original_buf = vim.api.nvim_get_current_buf()
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "one", "two", "three", "four" })
	vim.api.nvim_set_current_buf(bufnr)

	vim.cmd("runtime plugin/postilla.lua")
	postilla.comment = function(start_line, end_line)
		captured_start = start_line
		captured_end = end_line
	end
	-- Put the real function back even when the command fails, so later tests
	-- don't run against the stub.
	local ok, err = pcall(vim.cmd, "2,4PostillaComment")
	postilla.comment = original_comment
	vim.api.nvim_set_current_buf(original_buf)
	vim.api.nvim_buf_delete(bufnr, { force = true })

	assert_true(ok, err)
	assert_equal(2, captured_start)
	assert_equal(4, captured_end)
end)

test("comments on the whole file with PostillaCommentFile", function()
	local root = h.repository()
	h.write_file(root, "a.lua", { "local a = 1", "return a" })
	require("postilla.storage").setup({ state_dir = h.temporary_directory() })
	local original_buf = vim.api.nvim_get_current_buf()
	vim.cmd.edit(vim.fs.joinpath(root, "a.lua"))
	local bufnr = vim.api.nvim_get_current_buf()
	vim.cmd("runtime plugin/postilla.lua")

	vim.cmd("PostillaCommentFile")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "Split this file." })
	local ok, err = pcall(vim.fn.maparg("<C-s>", "i", false, true).callback)
	assert_true(ok, err)

	local comment = require("postilla.state").comments[1]
	assert_equal("a.lua", comment.file)
	assert_true(comment_model.is_file_level(comment))
	assert_equal(false, comment.stale)
	assert_equal("## a.lua (file-level)\nSplit this file.\n", require("postilla.revdiff").build({ comment }))

	h.finish_review()
	vim.api.nvim_set_current_buf(original_buf)
	vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test("returns to Normal mode after saving a comment", function()
	local original_win = vim.api.nvim_get_current_win()
	local original_buf = vim.api.nvim_get_current_buf()
	local saved_comment

	vim.bo[original_buf].swapfile = false
	vim.api.nvim_buf_set_lines(original_buf, 0, -1, false, { "one", "two", "three", "four" })
	vim.bo[original_buf].modified = false
	vim.api.nvim_win_set_cursor(original_win, { 3, 0 })

	ui.open_comment_window({ file = "lua/example.lua", start_line = 3, bufnr = original_buf }, function(comment)
		saved_comment = comment
	end)
	assert_true(vim.api.nvim_get_current_win() ~= original_win, "comment editor did not open in a separate window")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "Please simplify this" })

	local original_stopinsert = vim.cmd.stopinsert
	local stopped_insert = false
	vim.cmd.stopinsert = function()
		stopped_insert = true
		original_stopinsert()
	end
	local ok, err = pcall(vim.fn.maparg("<C-s>", "i", false, true).callback)
	vim.cmd.stopinsert = original_stopinsert

	assert_true(ok, err)
	assert_true(stopped_insert, "saving did not leave Insert mode")
	assert_equal(original_win, vim.api.nvim_get_current_win())
	assert_equal(3, vim.api.nvim_win_get_cursor(original_win)[1])
	assert_equal("Please simplify this", saved_comment)
end)

test("opens the comment editor in a floating window", function()
	local original_win = vim.api.nvim_get_current_win()
	local original_buf = vim.api.nvim_get_current_buf()

	ui.open_comment_window({ file = "lua/example.lua", start_line = 1, bufnr = original_buf }, function() end, nil, {
		layout = "float",
		height = 6,
		width = 40,
	})
	assert_equal("editor", vim.api.nvim_win_get_config(vim.api.nvim_get_current_win()).relative)

	vim.fn.maparg("<Esc>", "n", false, true).callback()
	assert_equal(original_win, vim.api.nvim_get_current_win())
end)

test("wraps and truncates text by screen cells", function()
	assert_equal("a bb|ccc|dddd", table.concat(text.wrap("a bb ccc dddd", 6), "|"))
	assert_equal("abcd|efgh|ij", table.concat(text.wrap("abcdefghij", 4), "|"))
	assert_equal("abc…", text.truncate("abcdefgh", 4, "…"))
	assert_equal("a...", text.truncate("abcdefgh", 4, "..."))
	assert_equal("abc", text.truncate("abc", 4, "…"))
end)

local markers = require("postilla.markers")

local function card_text(options)
	local parts = {}
	for _, line in ipairs(markers.card_lines({ id = "R1", start_line = 3, comment = "te vaag" }, options)) do
		for _, chunk in ipairs(line) do
			table.insert(parts, chunk[1])
		end
	end
	return table.concat(parts, "")
end

test("card shows the edit hint by default", function()
	assert_true(card_text({ max_lines = 5, width = 80 }):find("PostillaEdit", 1, true) ~= nil)
end)

test("card hides the edit hint when marker.hint is false", function()
	assert_true(card_text({ hint = false, max_lines = 5, width = 80 }):find("PostillaEdit", 1, true) == nil)
end)

-- A plain file outside Git with three lines, open in the current window.
local function open_plain_file()
	local root = h.temporary_directory()
	h.write_file(root, "spec.md", { "een", "twee", "drie" })
	h.setup()
	local original_buf = vim.api.nvim_get_current_buf()
	vim.cmd.edit(vim.fs.joinpath(root, "spec.md"))
	return original_buf, vim.api.nvim_get_current_buf()
end

local function close_plain_file(original_buf, bufnr)
	h.finish_review()
	vim.api.nvim_set_current_buf(original_buf)
	vim.api.nvim_buf_delete(bufnr, { force = true })
end

local function save_text(text)
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { text })
	vim.fn.maparg("<C-s>", "i", false, true).callback()
end

-- The line numbers in the saved session, read the way scripts/review.lua reads them.
local function saved_start_lines()
	local state = require("postilla.state")
	local data = vim.json.decode(table.concat(vim.fn.readfile(require("postilla.session").path(state.root)), "\n"))
	return vim.tbl_map(function(comment)
		return comment.start_line
	end, data.comments)
end

test("writing the file saves where the comments moved to", function()
	local original_buf, bufnr = open_plain_file()
	vim.api.nvim_win_set_cursor(0, { 3, 0 })
	h.save_comment("waarom?")

	vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { "nieuw", "nog een" })
	vim.cmd.write()

	assert_equal(vim.inspect({ 5 }), vim.inspect(saved_start_lines()))
	close_plain_file(original_buf, bufnr)
end)

test("leaving Neovim saves where the comments moved to", function()
	local original_buf, bufnr = open_plain_file()
	vim.api.nvim_win_set_cursor(0, { 3, 0 })
	h.save_comment("waarom?")

	vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { "nieuw" })
	vim.api.nvim_exec_autocmds("VimLeavePre", {})

	assert_equal(vim.inspect({ 4 }), vim.inspect(saved_start_lines()))
	close_plain_file(original_buf, bufnr)
end)

test("comment on a line with a comment edits it", function()
	local original_buf, bufnr = open_plain_file()
	vim.api.nvim_win_set_cursor(0, { 2, 0 })
	h.save_comment("eerste")

	vim.api.nvim_win_set_cursor(0, { 2, 0 })
	postilla.comment()
	assert_equal("eerste", vim.api.nvim_buf_get_lines(0, 0, -1, false)[1])
	save_text("tweede")

	local comments = require("postilla.state").comments
	assert_equal(1, #comments)
	assert_equal("tweede", comments[1].comment)
	close_plain_file(original_buf, bufnr)
end)

test("comment on the same range edits it, a different range makes a new one", function()
	local original_buf, bufnr = open_plain_file()
	postilla.comment(2, 3)
	save_text("stuk")

	postilla.comment(2, 3)
	assert_equal("stuk", vim.api.nvim_buf_get_lines(0, 0, -1, false)[1])
	save_text("stuk beter")
	postilla.comment(1, 2)
	save_text("ander stuk")

	local comments = require("postilla.state").comments
	assert_equal(2, #comments)
	assert_equal("stuk beter", comments[1].comment)
	close_plain_file(original_buf, bufnr)
end)

test("saving an empty edit deletes the comment", function()
	local original_buf, bufnr = open_plain_file()
	vim.api.nvim_win_set_cursor(0, { 2, 0 })
	h.save_comment("weg ermee")

	vim.api.nvim_win_set_cursor(0, { 2, 0 })
	postilla.comment()
	save_text("")

	assert_equal(0, #require("postilla.state").comments)
	close_plain_file(original_buf, bufnr)
end)
