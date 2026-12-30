--!strict
-- Vêtements : lire ce que porte quelqu'un, composer « le corps du joueur + les habits d'un autre », et mettre le tout.
-- Le jeu donne la liste des pièces portées, corps compris (tête, cheveux, peau), et la catégorie de chacune.
-- Mêmes fonctions du jeu que rivals_tenue (Rivals), déjà éprouvées sur nos rivaux.
local Tenue = {}

local AUCUN = string.rep("\0", 16)
local MAX_KITS = 90

export type Piece = { kit: number, var: number, cat: number, corps: boolean }

local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end

-- Catégories (chaque nom existe aussi avec « alt » et « proxy » devant).
local function table_de(noms: string): { [number]: boolean }
    local t: { [number]: boolean } = {}
    for nom in string.gmatch(noms, "%S+") do
        for _, avant in { "", "alt", "proxy" } do
            t[bit32.band(vise.joaat(avant .. nom), 0xFFFFFFFF)] = true
        end
    end
    return t
end
local CORPS = table_de("heads head hair beards beard mustaches mustache facialhair facial_hair eyebrows brows eyes eyelashes lashes "
    .. "teeth grills bodies body hands feet nails tattoos makeup chesthair piercings earrings skin haircolor hair_color "
    .. "beardcolor browcolor scars freckles stubble goatees sideburns fullbody basetops basebottoms bodyuppers bodylowers")
local ENTIER = table_de("dress costume swimsuit cycling")
local HAUT = table_de("shirts tshirts tanktops sweatshirts hoodies jackets coats bras bodice vests gilets")
local BAS = table_de("pants shorts skirts")
local INTIME = table_de("undies lingerie bras")
Tenue.CORPS, Tenue.ENTIER, Tenue.HAUT, Tenue.BAS = CORPS, ENTIER, HAUT, BAS

-- Le jeu oublie la catégorie d'une pièce de PNJ dès qu'il décharge sa tenue (0 dans le journal du 29/12). Elle passait alors
-- pour un morceau du corps : l'uniforme restait par bouts et les gants ne partaient plus. On garde donc ce qu'on a su d'elle.
local connues: { [number]: { cat: number, corps: boolean } } = {}
function Tenue.lire(ped: string): { Piece }?
    local ok, brut = appel("PED::_GET_EQUIPPED_ITEM_KIT_DATA_FOR_PED", "h->u64", ped)
    local a = if ok then tonumber(brut) else nil
    if a == nil or a < 0x10000 or a >= 0x7FFFFFFFF000 then
        return nil
    end
    local tete = vise.memory.read(a, 0x28)
    if tete == nil or buffer.len(tete) < 0x28 then
        return nil
    end
    local n, taille = buffer.readu32(tete, 8), buffer.readu32(tete, 0x10)
    if n == 0 or n > MAX_KITS or taille < 12 or taille > 64 then
        return nil
    end
    local b = vise.memory.read(a + 0x28, n * taille)
    if b == nil or buffer.len(b) < n * taille then
        return nil
    end
    local l: { Piece } = {}
    for i = 0, n - 1 do
        local kit = buffer.readu32(b, i * taille)
        if kit ~= 0 then
            local okg, gere = appel("MISC::_IS_KIT_MANAGED", "u32->b", kit)
            local okc, cat = appel("MISC::_GET_KIT_CATEGORY", "u32->u32", kit)
            local c = if okc and type(cat) == "number" then bit32.band(cat, 0xFFFFFFFF) else 0
            local corps = not okg or gere == true or CORPS[c] == true
            if c ~= 0 then
                connues[kit] = { cat = c, corps = corps }
            elseif connues[kit] ~= nil then
                c, corps = connues[kit].cat, connues[kit].corps
            end
            table.insert(l, { kit = kit, var = buffer.readu32(b, i * taille + 4), cat = c, corps = corps })
        end
    end
    return if #l >= 3 then l else nil
end

-- Sous-vêtements du jeu, du plus voulu au plus sûr. Une fois déshabillée, une personne n'est jamais nue : si aucun de ces
-- ensembles n'est accepté en entier, elle garde ses vêtements.
local BASE = 0x44E21C90 -- variante d'origine
local SOUS = {
    homme = { { 0x8211522F }, { 0x26C92478 } }, -- slip Meat Shield ; short de bain noir uni
    femme = { { 0xC83CACB1, 0xB6BA92D3 }, { 0x0FDBD03B } }, -- brassière Eris et culotte ; maillot une pièce
}
local NOTRES: { [number]: boolean } = {}
for _, choix in { SOUS.homme, SOUS.femme } do
    for _, l in choix do
        for _, kit in l do
            NOTRES[kit] = true
        end
    end
end

-- Les habits seuls, et s'ils suffisent à habiller quelqu'un : un bas (et un haut pour une femme), ou une pièce entière.
function Tenue.habits(l: { Piece }, homme: boolean): ({ Piece }, boolean)
    local h: { Piece } = {}
    local haut, bas, entier = false, false, false
    for _, p in l do
        if not p.corps and p.cat ~= 0 then
            table.insert(h, p)
            if not NOTRES[p.kit] then -- déjà déshabillé par nous : plus rien à prendre
                haut = haut or HAUT[p.cat] == true
                -- Un maillot de bain compte : à la plage, c'est toute la tenue.
                bas = bas or BAS[p.cat] == true or INTIME[p.cat] == true and not HAUT[p.cat]
                entier = entier or ENTIER[p.cat] == true
            end
        end
    end
    return h, entier or (bas and (haut or homme))
end

function Tenue.sous_vetements(corps: { Piece }, homme: boolean, essai: number): { Piece }?
    local choix = (if homme then SOUS.homme else SOUS.femme)[essai]
    if choix == nil then
        return nil
    end
    local l: { Piece } = {}
    for _, p in corps do
        if p.corps then
            table.insert(l, p)
        end
    end
    if #l == 0 then
        return nil
    end
    for _, kit in choix do
        local ok, cat = appel("MISC::_GET_KIT_CATEGORY", "u32->u32", kit)
        local c = if ok and type(cat) == "number" then bit32.band(cat, 0xFFFFFFFF) else 0
        if c == 0 then
            return nil -- pièce inconnue du jeu
        end
        -- « corps » : si le jeu refuse cette pièce, rien ne change.
        table.insert(l, { kit = kit, var = BASE, cat = c, corps = false })
    end
    return l
end

-- Le corps du joueur (et ce que le jeu ne classe pas), habillé des vêtements de l'autre.
function Tenue.composer(moi: { Piece }, habits: { Piece }): { Piece }?
    local l: { Piece } = {}
    local pris: { [number]: boolean } = {}
    local corps = 0
    for _, p in moi do
        if p.corps or p.cat == 0 then
            table.insert(l, p)
            pris[p.kit] = true
            corps += if p.corps then 1 else 0
        end
    end
    if corps == 0 then
        return nil -- sans son corps, il serait invisible : on ne touche à rien
    end
    for _, p in habits do
        if not pris[p.kit] then
            table.insert(l, p)
            pris[p.kit] = true
        end
    end
    return l
end

function Tenue.ecrire(l: { Piece }): string
    local t: { string } = {}
    for _, p in l do
        table.insert(t, string.format("%08X:%08X:%08X:%d", p.kit, p.var, p.cat, if p.corps then 1 else 0))
    end
    return table.concat(t, ",")
end
function Tenue.relire(s: any): { Piece }?
    if type(s) ~= "string" or #s > MAX_KITS * 30 then
        return nil
    end
    local l: { Piece } = {}
    for _, m in string.split(s, ",") do
        local k, v, c, g = string.match(m, "^(%x+):(%x+):(%x+):([01])$")
        if k == nil then
            return nil
        end
        table.insert(l, { kit = tonumber(k, 16) :: number, var = tonumber(v :: string, 16) :: number,
            cat = tonumber(c :: string, 16) :: number, corps = g == "1" })
        local p = l[#l]
        if p.cat ~= 0 and connues[p.kit] == nil then
            connues[p.kit] = { cat = p.cat, corps = p.corps }
        end
    end
    return if #l >= 3 then l else nil
end

-- Chapeau, casque et lunettes.
local TOMBE = table_de("hats headwear headgear helmets eyewear glasses sunglasses")
TOMBE[0xAA762282], TOMBE[0xD49A5421] = true, true -- rangées avec les lunettes dans le code du jeu, sans nom connu
-- Le jeu les gère tout seul : un déguisement ne les prend jamais, et ceux que vous portez restent.
function Tenue.tete(l: { Piece }): { Piece }
    local t: { Piece } = {}
    for _, p in l do
        if TOMBE[p.cat] and not p.corps then
            table.insert(t, p)
        end
    end
    return t
end
function Tenue.sans_tete(l: { Piece }): { Piece }
    local t: { Piece } = {}
    for _, p in l do
        if p.corps or not TOMBE[p.cat] then
            table.insert(t, p)
        end
    end
    return t
end
function Tenue.et(a: { Piece }, b: { Piece }): { Piece }
    local l = table.clone(a)
    for _, p in b do
        table.insert(l, p)
    end
    return l
end

-- Part (0 à 1) des habits voulus qui sont portés.
function Tenue.part(voulu: { Piece }, porte: { Piece }?): number
    local a: { [number]: boolean } = {}
    for _, p in porte or {} do
        a[p.kit] = true
    end
    local n, bons = 0, 0
    for _, p in voulu do
        if not p.corps and p.cat ~= 0 then
            n += 1
            bons += if a[p.kit] then 1 else 0
        end
    end
    return if n > 0 then bons / n else 0
end

-- Tous les habits portés font-ils partie de ces habits-là ? (au moins un, et aucun d'ailleurs)
function Tenue.partie_de(porte: { Piece }, habits: { Piece }): boolean
    local a: { [number]: boolean } = {}
    for _, p in habits do
        a[p.kit] = true
    end
    local n = 0
    for _, p in porte do
        if not p.corps and p.cat ~= 0 then
            if not a[p.kit] then
                return false
            end
            n += 1
        end
    end
    return n > 0
end
-- La même part, sur l'essentiel seulement (haut, bas, pièce entière) : un chapeau ou des lunettes n'y changent rien.
local function essentiel(p: Piece): boolean
    return HAUT[p.cat] == true or BAS[p.cat] == true or ENTIER[p.cat] == true
end
function Tenue.part_base(voulu: { Piece }, porte: { Piece }?): number
    local l: { Piece } = {}
    for _, p in voulu do
        if not p.corps and essentiel(p) then
            table.insert(l, p)
        end
    end
    return Tenue.part(if #l > 0 then l else voulu, porte)
end
-- Le haut ou le bas de ces habits a-t-il été ôté en entier (roue du jeu) ? Le déguisement n'en est plus un.
function Tenue.entamee(voulu: { Piece }, porte: { Piece }): boolean
    local a: { [number]: boolean } = {}
    for _, p in porte do
        a[p.kit] = true
    end
    for _, genre in { HAUT, BAS, ENTIER } do
        local n, reste = 0, 0
        for _, p in voulu do
            if genre[p.cat] and not p.corps then
                n += 1
                reste += if a[p.kit] then 1 else 0
            end
        end
        if n > 0 and reste == 0 then
            return true
        end
    end
    return false
end
-- Porte-t-on encore le haut, le bas ou la pièce entière de ces habits-là, sans que ce soit aussi à vous ?
function Tenue.garde_essentiel(porte: { Piece }, habits: { Piece }, propres: { Piece }): boolean
    local a_eux: { [number]: boolean } = {}
    for _, p in habits do
        a_eux[p.kit] = essentiel(p) and not p.corps
    end
    for _, p in propres do
        a_eux[p.kit] = false
    end
    for _, p in porte do
        if a_eux[p.kit] then
            return true
        end
    end
    return false
end
-- Ce qui est porté sans être ni du corps, ni l'essentiel, ni dans aucune des listes données : chapeau, lunettes, masque...
function Tenue.ajouts(porte: { Piece }, ...: { Piece }): { Piece }
    local connus: { [number]: boolean } = {}
    for _, l in { ... } do
        for _, p in l do
            connus[p.kit] = true
        end
    end
    local a: { Piece } = {}
    for _, p in porte do
        if not p.corps and p.cat ~= 0 and not essentiel(p) and not INTIME[p.cat] and not connus[p.kit] then
            table.insert(a, p)
        end
    end
    return a
end
-- Des habits avec ces ajouts, qui remplacent les pièces du même genre (le chapeau choisi à la place de la casquette).
function Tenue.avec(habits: { Piece }, ajouts: { Piece }): { Piece }
    local genres: { [number]: boolean } = {}
    for _, p in ajouts do
        genres[p.cat] = true
    end
    local l = table.clone(ajouts)
    for _, p in habits do
        if not genres[p.cat] then
            table.insert(l, p)
        end
    end
    return l
end

local PIEDS = table_de("shoes boots sneakers sandals heels footwear")
-- Mort, arrestation, roue : le jeu remet vos habits par-dessus le déguisement et y laisse la radio, l'insigne, les bottes...
-- Rend ce qu'il faut porter pour ne plus rien garder du déguisement, ou nil s'il n'y a rien à faire. Seulement si vous êtes
-- déjà habillé sans lui : jamais à moitié nu, jamais pieds nus.
-- `chaussures` : vos habits sont revenus sans elles (vu en jeu le 27/12) ; elles comptent alors comme manquantes.
function Tenue.sans_restes(porte: { Piece }, habits: { Piece }, propres: { Piece }, homme: boolean, chaussures: boolean?): ({ Piece }?, number)
    local a_eux: { [number]: boolean } = {}
    for _, p in habits do
        if not p.corps and p.cat ~= 0 then
            a_eux[p.kit] = true
        end
    end
    for _, p in propres do
        a_eux[p.kit] = nil
    end
    local l: { Piece }, restes: { Piece } = {}, {}
    local genres: { [number]: boolean } = {}
    local pieds = false
    for _, p in porte do
        if a_eux[p.kit] and not p.corps then
            table.insert(restes, p)
        else
            table.insert(l, p)
            genres[p.cat] = true
            pieds = pieds or PIEDS[p.cat] == true
        end
    end
    local _, assez = Tenue.habits(l, homme)
    local nu_pieds = not pieds and (#restes > 0 or chaussures == true and Tenue.partie_de(porte, propres))
    if not assez or #restes == 0 and not nu_pieds then
        return nil, 0
    end
    local n = 0
    for _, r in restes do
        local a_nous: Piece? = nil
        for _, p in propres do
            if not p.corps and not genres[p.cat] and (p.cat == r.cat or PIEDS[r.cat] and PIEDS[p.cat] and not pieds) then
                a_nous = p
                break
            end
        end
        if a_nous ~= nil then
            table.insert(l, a_nous)
            genres[a_nous.cat] = true
            pieds = pieds or PIEDS[a_nous.cat] == true
            n += 1
        elseif PIEDS[r.cat] and not pieds then
            table.insert(l, r) -- rien d'autre à mettre aux pieds
            pieds = true
        else
            n += 1
        end
    end
    for _, p in propres do
        if nu_pieds and not pieds and PIEDS[p.cat] and not p.corps then
            table.insert(l, p)
            pieds = true
            n += 1
        end
    end
    return if n > 0 then l else nil, n
end
-- La tenue 0 sans ce qui venait du déguisement (jusqu'à la 0.3.27, ces restes pouvaient y entrer).
function Tenue.sans(propres: { Piece }, habits: { Piece }, homme: boolean): ({ Piece }, number)
    local a_eux: { [number]: boolean } = {}
    for _, p in habits do
        a_eux[p.kit] = true
    end
    local l: { Piece } = {}
    for _, p in propres do
        if p.corps or p.cat == 0 or PIEDS[p.cat] or essentiel(p) or not a_eux[p.kit] then
            table.insert(l, p)
        end
    end
    return l, #propres - #l
end

-- Vos habits enregistrés, s'ils ne sont jamais revenus depuis le déguisement : ni remis (pieds), ni remplacés par vous (choisi).
function Tenue.perdue(r: any, porte: { Piece }?): { Piece }?
    if type(r) ~= "table" or r.pieds == true and r.rendu ~= true or r.choisi == true or porte == nil then
        return nil
    end
    local propres = Tenue.relire(r.propres)
    return if propres ~= nil and Tenue.part_base(propres, porte) < 0.6 then propres else nil
end

-- Vos habits rendus par nous, puis la partie quittée sans sauvegarde : le jeu recharge les anciens (30/12). `r.rendu` s'en souvient.
-- `s` : l'état de ce personnage depuis le chargement du script. Appelé toutes les 1,5 s, hors déguisement.
-- « remettre » : la partie chargée ne les a pas ; « gardes » : elle les a ; « choisi » : vous vous êtes changé depuis ; sinon nil.
function Tenue.rendue(r: any, porte: { Piece }?, s: { n: number, charge: boolean, oui: boolean? }): string?
    if type(r) ~= "table" or r.rendu ~= true or porte == nil then
        return nil
    end
    local propres = Tenue.relire(r.propres)
    if propres == nil then
        return nil
    end
    local oui = Tenue.part_base(propres, porte) >= 0.6
    s.n = if s.oui == oui then s.n + 1 else 1
    s.oui = oui
    -- Six secondes de suite pour les remettre, douze pour le reste : le jeu habille par étapes.
    if s.n < (if s.charge or oui then 8 else 4) or s.charge and oui then
        return nil
    end
    local avant = s.charge
    s.n, s.charge = 0, true
    return if avant then "choisi" elseif oui then "gardes" else "remettre"
end

-- Copie, gardée par le jeu, de ce que porte quelqu'un : la manière la plus sûre de tout lui rendre plus tard.
function Tenue.copier(ped: string): number?
    local ok, c = appel("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if not ok or type(c) ~= "number" then
        return nil
    end
    local okc, fait = appel("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, c)
    if okc and fait == true then
        return c
    end
    Tenue.rendre(c)
    return nil
end
-- La tenue enregistrée du personnage, que le jeu ressort (animation, mort, chargement) : celle qu'il porte, comme le jeu le fait
-- lui-même après un chapeau (relevé du 30/12). `qui` : le personnage. Rend ce qui s'est passé, pour le journal.
local COURANTE = 0x9D26590D
function Tenue.enregistrer(ped: string, qui: number): string
    local ok, actif = appel("PERSCHAR::_GET_ACTIVE_PERSCHAR_OUTFIT_HASH", "u32,i32->u32", qui, 1)
    if not ok or type(actif) ~= "number" or bit32.band(actif, 0xFFFFFFFF) ~= COURANTE then
        return "inchangée, emplacement inattendu"
    end
    local okc, c = appel("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if not okc or type(c) ~= "number" then
        return "inchangée, pas de collection"
    end
    local okl, lue = appel("MISC::_COPY_PED_BASE_OUTFIT_TO_COLLECTION", "h,i32->b", ped, c)
    local okm, mise = false, nil :: any
    if okl and lue == true then
        okm, mise = appel("MISC::_COPY_OUTFIT_COLLECTION_TO_PERSCHAR_OUTFIT", "u32,i32,u32->b", qui, c, COURANTE)
    end
    appel("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", c)
    return if okm and mise == true then "à jour" else "refusée"
end
function Tenue.rendre(c: number?)
    if c ~= nil then
        appel("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", c)
    end
end

-- Mise en cours : `avancer(dt)` rend nil, puis "ok", "inchange" (rien n'a bougé) ou "rate" (tenue peut-être incomplète).
-- `copie` : une copie gardée par le jeu à remettre telle quelle ; sinon les pièces de `voulu` sont rassemblées.
function Tenue.mettre(ped: string, voulu: { Piece }, copie: number?, log: (string) -> ())
    local J = { t = 0.0 }
    local coll = copie
    local phase = if copie ~= nil then "demande" else "pieces"
    local reste = table.clone(voulu)
    local requete: string? = nil
    local pause = 0.0

    function J.annuler()
        if coll ~= nil and coll ~= copie then
            Tenue.rendre(coll)
        end
        coll = nil
    end
    local function fin(r: string, m: string): string
        J.annuler()
        log("tenue : " .. m)
        return r
    end

    function J.avancer(dt: number): string?
        J.t += dt
        pause -= dt
        if pause > 0 then
            return nil
        end
        pause = 0.1
        if phase == "pieces" then
            if coll == nil then
                local ok, c = appel("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
                if not ok or type(c) ~= "number" then
                    return fin("inchange", "le jeu ne donne pas de collection")
                end
                coll = c
            end
            local encore: { Piece } = {}
            for _, p in reste do
                local ok, mis = appel("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", coll, string.format("0x%08X%08X", p.var, p.kit))
                if not ok or mis ~= true then
                    table.insert(encore, p)
                end
            end
            reste = encore
            if #reste > 0 then
                if J.t < 3 then
                    return nil
                end
                -- Un accessoire refusé, tant pis ; un morceau du corps, un haut ou un bas, non : il manquerait quelque chose.
                for _, p in reste do
                    if p.corps or INTIME[p.cat] or HAUT[p.cat] or BAS[p.cat] or ENTIER[p.cat] then
                        return fin("inchange", string.format("pièce indispensable refusée : %08X (catégorie %08X), %d refus en tout", p.kit, p.cat, #reste))
                    end
                end
                log(string.format("tenue : %d accessoire(s) refusé(s), on continue", #reste))
            end
            phase = "demande"
        end
        if phase == "demande" then
            local ok, pris = appel("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", coll)
            if not ok or pris ~= true then
                return fin("inchange", "chargement refusé : " .. tostring(pris))
            end
            phase = "chargement"
        elseif phase == "chargement" then
            if J.t > 10 then
                return fin("inchange", "chargement trop long")
            end
            if requete == nil then
                local ok, r = appel("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", coll)
                if not ok or type(r) ~= "string" or #r ~= 16 or string.sub(r, 1, 8) == string.sub(AUCUN, 1, 8) then
                    return nil
                end
                requete = r
            end
            local ok, pret = appel("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", requete)
            if not ok or pret ~= true then
                return nil
            end
            phase = "pret"
            pause = 0
        elseif phase == "pret" then
            J.pret = true
            if J.attendre then
                return nil -- le geste n'est pas fini : on change au bon moment
            end
            local ok, mis = appel("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", ped, requete, false)
            if not ok or mis ~= true then
                return fin("inchange", "pose refusée : " .. tostring(mis))
            end
            phase, pause = "controle", 0.6
        elseif phase == "controle" then
            local part = Tenue.part(voulu, Tenue.lire(ped))
            return fin(if part >= 0.6 then "ok" else "rate", string.format("%.0f %% des habits portés, en %.1f s", part * 100, J.t))
        end
        return nil
    end
    J.attendre, J.pret = false, false
    return J
end

return Tenue
