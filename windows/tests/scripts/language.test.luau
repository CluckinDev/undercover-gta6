--!strict
-- The prompts follow the game's language, and fall back to English.
local T = require("vise_test")
local Langue = require("infiltration_langue")
local Prompt = require("prompt_helpers")

local function ask(code: string, text: string): string
    T.fake("LOCALIZATION::GET_CURRENT_LANGUAGE", "u32", vise.joaat(code))
    return Langue.texte(text)
end

T.test("known languages", function()
    T.equal(vise.joaat("de"), 0x64CB58DA) -- what the game answers in German
    T.equal(ask("de", "Take clothes"), "Kleidung nehmen")
    T.equal(ask("fr", "Blend in"), "Se fondre dans le décor")
    T.equal(ask("ja", "Take your clothes back"), "自分の服を取り戻す")
end)

T.test("English and unknown languages stay English", function()
    T.equal(ask("en", "Blend in"), "Blend in")
    T.equal(ask("xx", "Take clothes"), "Take clothes")
    T.equal(ask("de", "SOMETHING ELSE"), "SOMETHING ELSE")
end)

T.test("every language has every text, short enough for a prompt", function()
    for _, code in { "de", "fr", "it", "es", "es-mx", "pt-br", "pl", "ru", "ko", "ja", "zh-cn", "zh-tw" } do
        for _, text in { "Take clothes", "Take your clothes back", "Blend in" } do
            local s = ask(code, text)
            T.truthy(s ~= text and #s <= (Prompt :: any).MAX_TEXT)
        end
    end
end)
