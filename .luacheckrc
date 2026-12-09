-- luacheck configuration (run by .github/workflows/lint.yml)
std = "lua51"
max_line_length = false
codes = true

exclude_files = { ".release/**" }

-- The WoW API is hundreds of globals that are read freely. Writing a global
-- that isn't listed below is still reported, which catches a forgotten "local".
ignore = {
    "113", -- accessing an undefined global (WoW API / Blizzard UI)
    "212", -- unused argument (event and script handler signatures)
}

globals = {
    "TotemSyncDB",
    "SLASH_TOTEMSYNC1",
    "SLASH_TOTEMSYNC2",
    "SlashCmdList",
}
