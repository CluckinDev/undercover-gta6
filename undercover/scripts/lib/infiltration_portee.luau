--!strict
-- « Que portez-vous ? » : reconnaît une tenue de métier d'après les habits portés, d'où qu'ils viennent (garde-robe, magasin, tenue trouvée).
-- Seuls comptent le haut, le bas et la pièce entière : chapeau, lunettes, gants et chaussures sont libres, un gilet par-dessus aussi.
local Tenue = require("infiltration_tenue")
local P: any = {
    GRILLEE_S = 0,
    temoins = {} :: { number },
    grillees = {} :: { [string]: number },
    SUR_PLACE = { staff = true, security = true, construction = true, prisoner = true } :: { [string]: boolean },
}
export type Tenue = { homme: boolean, genre: string, souche: string, nom: string, pieces: { [number]: boolean }, n: number }
local PAR_PIECE: { [number]: { Tenue } } = {}
local GILET: { [number]: boolean } = {}
for _, nom in { "vests", "altvests", "proxyvests" } do
    GILET[bit32.band(vise.joaat(nom), 0xFFFFFFFF)] = true
end
P.nombre = 0
local ok, LISTE = pcall(require, "undercover_leonida")
if ok and type(LISTE) == "table" then
    for _, l in LISTE :: any do
        local t: Tenue = { homme = l[1] == "homme", genre = l[2], souche = l[3], nom = l[4], pieces = {}, n = 0 }
        for h in string.gmatch(l[5], "%x+") do
            local k = tonumber(h, 16) :: number
            t.pieces[k] = true
            t.n += 1
            PAR_PIECE[k] = PAR_PIECE[k] or {}
            table.insert(PAR_PIECE[k], t)
        end
        P.nombre += 1
        if P.nombre % 20 == 1 and #P.temoins < 16 then
            table.insert(P.temoins, (next(t.pieces)))
        end
    end
end
local function genre_de(cat: number): number -- 1 haut, 2 bas, 3 pièce entière
    return if Tenue.ENTIER[cat] then 3 elseif Tenue.BAS[cat] then 2 elseif Tenue.HAUT[cat] then 1 else 0
end
local cats: { [number]: number } = {}
local function categorie(kit: number): number
    local c = cats[kit]
    if c == nil then
        local okc, v = pcall(vise.native.call, "MISC::_GET_KIT_CATEGORY", "u32->u32", kit)
        c = if okc and type(v) == "number" then bit32.band(v, 0xFFFFFFFF) else 0
        if c ~= 0 then
            cats[kit] = c
        end
    end
    return c
end
function P.reconnaitre(porte: { any }?, homme: boolean): Tenue?
    if porte == nil then
        return nil
    end
    local base: { number } = {}
    local a: { [number]: boolean } = {}
    local haut, bas = false, false
    for _, p in porte do
        a[p.kit] = true
        local g = if p.corps then 0 else genre_de(p.cat)
        if g ~= 0 and not GILET[p.cat] then
            table.insert(base, p.kit)
            haut = haut or g ~= 2
            bas = bas or g ~= 1
        end
    end
    if not haut or not bas then
        return nil
    end
    local mieux: Tenue? = nil
    local note = 0
    for _, t in PAR_PIECE[base[1]] or {} do
        local bon = t.homme == homme
        for _, k in base do
            bon = bon and t.pieces[k] == true
        end
        if bon then
            local n = 0
            for k in t.pieces do
                if a[k] then
                    n += 1
                else
                    local c = categorie(k)
                    bon = bon and (genre_de(c) == 0 or GILET[c] == true) -- la veste de l'uniforme manque
                end
            end
            if bon and n > note then
                mieux, note = t, n
            end
        end
    end
    return mieux
end
return P
