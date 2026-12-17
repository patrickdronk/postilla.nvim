-- Reading and clearing comments from outside Neovim (scripts/review.lua).
local h = require("tests.helpers")
local test, assert_equal, assert_true = h.test, h.assert_equal, h.assert_true

local cli = require("postilla.cli")

-- A session file in state_root for the project at root, with these comments.
local function write_session(state_root, name, root, comments)
	local dir = vim.fs.joinpath(state_root, "projects", name)
	vim.fn.mkdir(dir, "p")
	local data = { version = 4, root = root, next_id = #comments + 1, comments = comments }
	vim.fn.writefile({ vim.json.encode(data) }, vim.fs.joinpath(dir, "session.json"))
	return vim.fs.joinpath(dir, "session.json")
end

local function comment(id, root, file, start_line, end_line, text)
	return { id = id, root = root, file = file, start_line = start_line, end_line = end_line, comment = text }
end

-- A temporary docs folder with spec.md, and an empty state folder.
local function fixture()
	local root = h.temporary_directory()
	h.write_file(root, "docs/spec.md", { "een", "twee", "drie", "vier" })
	h.write_file(root, "docs/other.md", { "x" })
	return root, h.temporary_directory()
end

test("export returns comments with their current lines", function()
	local root, state_root = fixture()
	write_session(state_root, "docs-1", root, {
		comment("R2", root, "docs/spec.md", 3, 4, "samen"),
		comment("R1", root, "docs/spec.md", 2, nil, "waarom?"),
	})

	local found = cli.export(vim.fs.joinpath(root, "docs/spec.md"), state_root)

	assert_equal(2, #found)
	assert_equal("R1", found[1].id)
	assert_equal(2, found[1].end_line)
	assert_equal(vim.inspect({ "twee" }), vim.inspect(found[1].lines))
	assert_equal("waarom?", found[1].comment)
	assert_equal(vim.inspect({ "drie", "vier" }), vim.inspect(found[2].lines))
	h.finish_review()
end)

test("export_vindt_opmerkingen_in_elke_sessie", function()
	local root, state_root = fixture()
	local docs = vim.fs.joinpath(root, "docs")
	write_session(state_root, "a-1", root, { comment("R1", root, "docs/spec.md", 1, nil, "uit de repo") })
	write_session(state_root, "docs-2", docs, { comment("R1", docs, "spec.md", 2, nil, "uit de map") })

	local found = cli.export(vim.fs.joinpath(docs, "spec.md"), state_root)

	assert_equal(2, #found)
	assert_equal("uit de repo", found[1].comment)
	assert_equal("uit de map", found[2].comment)
	h.finish_review()
end)

test("export ignores other files, and a file without comments is empty", function()
	local root, state_root = fixture()
	write_session(state_root, "docs-1", root, { comment("R1", root, "docs/other.md", 1, nil, "elders") })

	assert_equal(0, #cli.export(vim.fs.joinpath(root, "docs/spec.md"), state_root))
	assert_equal(0, #cli.export(vim.fs.joinpath(root, "docs/spec.md"), h.temporary_directory()))
	h.finish_review()
end)

test("clear removes only that file's comments and drops an empty session", function()
	local root, state_root = fixture()
	local mixed = write_session(state_root, "mixed-1", root, {
		comment("R1", root, "docs/spec.md", 1, nil, "weg"),
		comment("R2", root, "docs/other.md", 1, nil, "blijft"),
	})
	local only = write_session(state_root, "only-2", root, { comment("R1", root, "docs/spec.md", 2, nil, "weg") })

	assert_equal(2, cli.clear(vim.fs.joinpath(root, "docs/spec.md"), state_root))

	assert_equal(0, vim.fn.filereadable(only))
	local left = vim.json.decode(table.concat(vim.fn.readfile(mixed), "\n"))
	assert_equal(1, #left.comments)
	assert_equal("blijft", left.comments[1].comment)
	assert_true(#cli.export(vim.fs.joinpath(root, "docs/spec.md"), state_root) == 0)
	h.finish_review()
end)
