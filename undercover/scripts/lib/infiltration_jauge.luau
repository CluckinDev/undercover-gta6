--!strict
-- La vigilance à l'image, toute au jeu : sa petite flèche au-dessus de la tête de qui se méfie (réglage World markers), et l'arc
-- autour du centre pour qui est hors de l'image. Ici, on ne donne que les valeurs ; libundercover.so fait le reste avec les
-- fonctions du jeu (bleu pour un policier, ambre sinon, couleur d'alerte à 100).
local Pont = require("infiltration_pont")

local Jauge = { dire = Pont.dire, texte = require("infiltration_langue").texte } -- rangés ici : Luau limite le nombre de variables du script

local MAX = 6
local ALERTE_S = 3.0
local SEUIL = 0.04

local log: (string) -> () = function() end
local branche: boolean? = nil -- nil : la bibliothèque n'a encore rien dit
local vue = false -- le jeu l'a bien dessinée au moins une fois
local alertes: { [string]: number } = {} -- personne -> secondes restantes
local voulues: { [string]: { [string]: number } } = {} -- source -> personne -> valeur
local compteur, attente, silence = 0, 0.0, 0.0
local dernier = ""
local temoin, demande = -1, 0.0 -- l'icône « Witness » de Public Eye : elle aussi reste visible dans le monde

local function hexa(h: string): string
    return (string.gsub(h, ".", function(c)
        return string.format("%02x", string.byte(c))
    end))
end

function Jauge.demarrer(l: (string) -> ())
    log = l
    vise.events.on("undercover.jauge", function(m: any)
        if type(m) ~= "table" then
            return
        end
        if branche == nil then
            log(if m.branche == true then "jauge : prête" else "jauge : absente (version du jeu inconnue)")
        end
        branche = m.branche == true
        if not vue and type(m.vus) == "string" and #m.vus > 0 then
            vue = true
            log("jauge : dessinée par le jeu")
        end
    end)
end
-- Pleine : la couleur d'alerte du jeu, quelques secondes.
function Jauge.alerter(h: string)
    if branche == true and alertes[h] == nil then
        alertes[h] = ALERTE_S
    end
end

-- Les personnes à montrer pour une source (« tenue », « arme ») ; une table vide les retire toutes.
function Jauge.montrer(source: string, l: { [string]: number })
    voulues[source] = l
end
-- Essai du menu : le journal redit quand le jeu la dessine.
function Jauge.chercher()
    vue = false
    log("jauge : essai")
end
function Jauge.active(): boolean
    return branche == true
end

function Jauge.avancer(dt: number, existe: (string) -> boolean)
    if not Jauge.active() then
        return
    end
    demande -= dt
    if demande <= 0 then
        demande = 3
        local ok, n = pcall(vise.exports.call, "public_eye.style")
        if not ok or type(n) ~= "number" then n = 0 end -- pas encore de témoin : le numéro d'une autre partie ne vaut plus rien
        if n ~= temoin then
            temoin = n
            pcall(vise.storage.set, "temoin", string.format("s%d", n))
        end
    end
    for h, t in table.clone(alertes) do
        alertes[h] = if t > dt and existe(h) then t - dt else nil :: any
    end
    attente += dt
    silence += dt
    if attente < 0.2 then
        return
    end
    attente = 0
    local haut: { [string]: number } = {}
    for _, l in voulues do
        for h, n in l do
            if n >= SEUIL and existe(h) then
                haut[h] = math.max(haut[h] or 0, math.min(n, 0.99)) -- 1 : réservé à l'alerte
            end
        end
    end
    for h in alertes do
        haut[h] = 1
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
    table.clear(alertes)
    table.clear(voulues)
    pcall(vise.storage.set, "jauge", "0;")
end

return Jauge
