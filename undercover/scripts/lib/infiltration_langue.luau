--!strict
-- Les invites dans la langue du jeu, sinon en anglais. Le texte anglais sert de clé.
-- To add or fix a language, edit the list below: codes of the language, then the three texts in the order of ANGLAIS.
local Langue = {}

local ANGLAIS = { "Take clothes", "Take your clothes back", "Blend in" }
local LANGUES: { { codes: { string }, textes: { string } } } = {
    { codes = { "de", "de-de" }, textes = { "Kleidung nehmen", "Eigene Kleidung zurückholen", "Untertauchen" } },
    { codes = { "fr", "fr-fr", "fr-ca" }, textes = { "Prendre les vêtements", "Reprendre vos vêtements", "Se fondre dans le décor" } },
    { codes = { "it", "it-it" }, textes = { "Prendi i vestiti", "Riprendi i tuoi vestiti", "Mimetizzati" } },
    { codes = { "es", "es-es", "es-mx", "es_mx", "es-419", "es_419", "es-us", "es_us" }, textes = { "Tomar la ropa", "Recuperar tu ropa", "Pasar desapercibido" } },
    { codes = { "pt", "pt-br", "pt_br", "pt-pt" }, textes = { "Pegar as roupas", "Recuperar suas roupas", "Misturar-se" } },
    { codes = { "pl", "pl-pl" }, textes = { "Zabierz ubranie", "Odzyskaj swoje ubranie", "Wtop się w otoczenie" } },
    { codes = { "ru", "ru-ru" }, textes = { "Забрать одежду", "Вернуть свою одежду", "Не выделяться" } },
    { codes = { "ko", "ko-kr", "kr" }, textes = { "옷 가져가기", "내 옷 되찾기", "주변에 섞이기" } },
    { codes = { "ja", "ja-jp", "jp" }, textes = { "服を奪う", "自分の服を取り戻す", "周囲に溶け込む" } },
    { codes = { "zh", "zh-cn", "zh_cn", "zh-hans", "zh_hans", "zhs", "chs", "cn" }, textes = { "拿走衣服", "取回自己的衣服", "融入环境" } },
    { codes = { "zh-tw", "zh_tw", "zh-hant", "zh_hant", "zh-hk", "zh_hk", "zht", "cht", "tw" }, textes = { "拿走衣服", "取回自己的衣服", "融入環境" } },
}

-- Le jeu répond par l'empreinte du code de sa langue (relevé : 0x64CB58DA pour « de »).
local par_empreinte: { [number]: { [string]: string } } = { [vise.joaat("en")] = {} }
for _, l in LANGUES do
    local mots: { [string]: string } = {}
    for i, a in ANGLAIS do
        mots[a] = l.textes[i]
    end
    for _, c in l.codes do
        par_empreinte[vise.joaat(c)] = mots
    end
end

local dite: number? = nil
-- Demandé à chaque invite : la langue peut changer en cours de partie.
function Langue.texte(anglais: string): string
    local ok, r = pcall(vise.native.call, "LOCALIZATION::GET_CURRENT_LANGUAGE", "->u32")
    if not ok or type(r) ~= "number" then
        return anglais
    end
    local mots = par_empreinte[r]
    if r ~= dite then
        dite = r
        vise.log(string.format("infiltration: langue du jeu 0x%08X%s", r, if mots == nil then ", inconnue : textes en anglais" else ""))
    end
    return if mots ~= nil then mots[anglais] or anglais else anglais
end

return Langue
