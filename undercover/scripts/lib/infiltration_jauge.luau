--!strict
-- La jauge de vigilance du jeu : un arc à pointe autour du centre de l'écran, tourné vers qui se méfie (vu en jeu le 27/12).
-- Ici, on pose une marque du jeu sur la personne et on donne la valeur ; libundercover.so la transmet à l'interface.
-- Le composant « vigilance » n'existe que dans cinq styles du jeu (données lues le 27/12). Règle du jeu (0x1ABD40) : bleu pour un
-- policier, ambre pour toute autre personne ; une fois pleine, une marque d'alerte.
local Pont = require("infiltration_pont")

local Jauge = { dire = Pont.dire }

local MAX = 6
local AMBRE, BLEU, ALERTE = 0x22ED9FE5, 0x745C312F, 0x7517AD6C
local ALERTE_S = 3.0
local SEUIL = 0.04
-- Chaque marque du jeu a une famille ; celle de la jauge est 0x7DD27EAB (0x1A8B5E), de base 0x94B56F02 (0x1AC982 ; vraie jauge relevée en jeu le 27/12).
-- Une marque est une base, puis des couches ajoutées.
local FAMILLE, BASE = 0x7DD27EAB, 0x94B56F02
local essai = false -- essai du menu : les marques posées vont au journal

local log: (string) -> () = function() end
local branche: boolean? = nil -- nil : la bibliothèque n'a encore rien dit
local vue = false -- le jeu l'a bien dessinée au moins une fois
local est_police: (string) -> boolean = function() return false end
local posees: { [string]: number } = {} -- personne -> marque
local refusees: { [string]: number } = {} -- personne -> passages à attendre avant de redemander
local alertes: { [string]: { id: number, t: number } } = {}
local voulues: { [string]: { [string]: number } } = {} -- source -> personne -> valeur
local compteur, attente, silence, vide = 0, 0.0, 0.0, true
local dernier = ""

local function hexa(h: string): string
    return (string.gsub(h, ".", function(c)
        return string.format("%02x", string.byte(c))
    end))
end
local function poser(h: string, style: number): number?
    local ok, id = pcall(vise.native.call, "MAP::BLIP_ADD_FOR_ENTITY", "u32,h,u32,i32,v3,b->i32", BASE, h, FAMILLE, 0, 0.0, 0.0, 0.0, false)
    if not ok or type(id) ~= "number" or id == 0 then
        log("jauge : marque refusée (" .. tostring(id) .. ")")
        return nil
    end
    pcall(vise.native.call, "MAP::BLIP_ADD_MODIFIER", "i32,u32->b", id, style)
    if essai then
        log(string.format("jauge : forme 1, marque %d", id))
    end
    return id
end
-- Les marques sont créées sans world_nav : il refuserait de les retirer. Le jeu remet le numéro à 0 une fois la marque partie.
local a_retirer: { [number]: number } = {} -- marque -> essais restants
local function retirer(id: number): boolean
    local b = buffer.create(8)
    buffer.writei32(b, 0, id)
    local ok, err = pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
    if ok and buffer.readi32(b, 0) == 0 then
        a_retirer[id] = nil
        return true
    end
    local n = (a_retirer[id] or 20) - 1
    a_retirer[id] = if n > 0 then n else nil :: any
    if n == 19 or n == 0 then
        log("jauge : marque " .. id .. (if n > 0 then " à retirer plus tard" else " jamais retirée") .. (if ok then "" else " (" .. tostring(err) .. ")"))
    end
    return false
end
local function enlever(h: string)
    local id = posees[h]
    if id ~= nil then
        posees[h] = nil
        retirer(id)
    end
end

function Jauge.demarrer(l: (string) -> (), police: (string) -> boolean)
    log, est_police = l, police
    vise.events.on("undercover.jauge", function(m: any)
        if type(m) ~= "table" then
            return
        end
        if branche == nil then
            log(if m.branche == true then "jauge : prête" else "jauge : absente (version du jeu inconnue)")
        end
        branche = m.branche == true
        if not vue and type(m.vus) == "string" and #m.vus > 0 then
            vue, essai = true, false
            log("jauge : dessinée par le jeu")
        end
    end)
end
-- Pleine : la marque d'alerte du jeu, quelques secondes.
function Jauge.alerter(h: string)
    if branche ~= true or alertes[h] ~= nil then
        return
    end
    enlever(h)
    local id = poser(h, ALERTE)
    if id ~= nil then
        alertes[h] = { id = id, t = ALERTE_S }
    end
end

-- Les personnes à montrer pour une source (« tenue », « arme ») ; une table vide les retire toutes.
function Jauge.montrer(source: string, l: { [string]: number })
    voulues[source] = l
end
-- Essai du menu : le journal redit quand le jeu la dessine.
function Jauge.chercher()
    vue, essai = false, true
    log("jauge : essai")
end
function Jauge.active(): boolean
    return branche == true
end

function Jauge.avancer(dt: number, existe: (string) -> boolean)
    if not Jauge.active() then
        return
    end
    for h, a in table.clone(alertes) do
        a.t -= dt
        if a.t <= 0 or not existe(h) then
            alertes[h] = nil
            retirer(a.id)
        end
    end
    attente += dt
    silence += dt
    if attente < 0.2 then
        return
    end
    attente = 0
    for id in table.clone(a_retirer) do
        retirer(id)
    end
    local haut: { [string]: number } = {}
    for _, l in voulues do
        for h, n in l do
            if n >= SEUIL and alertes[h] == nil and existe(h) then
                haut[h] = math.max(haut[h] or 0, n)
            end
        end
    end
    local liste: { string } = {}
    for h in haut do
        table.insert(liste, h)
    end
    table.sort(liste, function(a, b)
        return if haut[a] ~= haut[b] then haut[a] > haut[b] else a < b
    end)
    for i = #liste, MAX + 1, -1 do
        haut[liste[i]] = nil
        table.remove(liste, i)
    end
    for h in table.clone(posees) do
        if haut[h] == nil then
            enlever(h)
        end
    end
    for _, h in liste do
        if posees[h] == nil then
            local n = refusees[h] or 0
            if n > 0 then
                refusees[h] = n - 1
            else
                posees[h] = poser(h, if est_police(h) then BLEU else AMBRE) :: any
                refusees[h] = if posees[h] == nil then 10 else nil :: any
            end
        end
    end
    local t: { string } = {}
    for _, h in liste do
        table.insert(t, hexa(h) .. string.format("%02x", math.floor(math.clamp(haut[h], 0, 1) * 100 + 0.5)))
    end
    local texte = table.concat(t)
    if texte ~= dernier or (texte ~= "" and silence >= 1) then
        dernier, silence = texte, 0
        compteur = (compteur + 1) % 100000
        Pont.dire("jauge", compteur .. ";" .. texte)
    end
end

function Jauge.fermer()
    for h in table.clone(posees) do
        enlever(h)
    end
    for h, a in table.clone(alertes) do
        alertes[h] = nil
        retirer(a.id)
    end
end

return Jauge
