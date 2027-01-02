--!strict
-- Les prêteurs. Mesuré en jeu le 30/12 : le jeu oublie un vêtement 0,4 s après le départ de la dernière personne VENUE avec. Au premier
-- chapeau mis ou ôté, il refaisait alors votre tenue sans lui. Vous, ou quelqu'un que nous avons habillé, ne comptez pas ; la distance, si (350 m
-- essayés). Des personnes du même modèle viennent donc au-dessus de l'endroit, invisibles et figées, jusqu'à porter à elles toutes chaque
-- pièce ; seules celles qui en apportent une restent, tant que vous êtes déguisé.
local NpcDirector = require("npc_director")
local Tenue = require("infiltration_tenue")
local Preteur = {}

local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end
local troupe = NpcDirector.Director.new({ default_cleanup_mode = "release" })
type Porteur = { p: string, kits: { [number]: boolean } }
export type Pret = { modele: any, habits: any, la: { Porteur }, venu: string?, etape: string, t: number, essais: number, pret: boolean, fini: boolean, log: (string) -> () }
local tous: { Pret } = {}
-- Mesuré en jeu le 1/1/2027 : avec Leonida Outfitters, le jeu connaît tous les habits de PNJ, même portés par personne. Plus besoin de
-- prêteur, et le corps peut être déshabillé aussitôt. Vérifié à chaque prise, puis surveillé : une pièce oubliée fait revenir un prêteur.
local function connu(kit: number): boolean
    local ok, c = appel("MISC::_GET_KIT_CATEGORY", "u32->u32", kit)
    return ok and type(c) == "number" and c ~= 0
end
Preteur.temoins = {} :: { number } -- pièces prises çà et là dans les tenues de Leonida
local function catalogue(): boolean
    if #Preteur.temoins < 8 then
        return false
    end
    for _, k in Preteur.temoins do
        if not connu(k) then
            return false
        end
    end
    return true
end

local function manque(q: Pret): { number }
    local l = {}
    for _, k in q.habits do
        local trouve = k.corps == true
        for _, w in q.la do
            trouve = trouve or w.kits[k.kit] == true
        end
        if not trouve then
            table.insert(l, k.kit)
        end
    end
    return l
end
local function existe(p: string): boolean
    local ok, la = appel("ENTITY::DOES_ENTITY_EXIST", "h->b", p)
    return not ok or la == true
end
-- Un des nôtres : il ne voit rien et ne compte pas.
function Preteur.est(p: string): boolean
    for _, q in tous do
        if q.venu == p then
            return true
        end
        for _, w in q.la do
            if w.p == p then
                return true
            end
        end
    end
    return false
end
function Preteur.demander(modele: any, habits: any, log: (string) -> ()): Pret?
    if modele == nil or modele == "" then
        log("prêteur : modèle inconnu, l'uniforme ne tiendra pas à un changement de chapeau")
        return nil
    end
    local q: Pret = { modele = modele, habits = habits, la = {}, venu = nil, etape = "attente", t = 0, essais = 0, pret = false, fini = false, log = log }
    table.insert(tous, q)
    if catalogue() then
        q.etape, q.pret = "catalogue", true
        log("prêteur : inutile, le jeu connaît ces habits")
    end
    return q
end
function Preteur.finir(q: Pret?)
    if q == nil or q.fini then
        return
    end
    q.fini, q.pret = true, false
    if q.venu ~= nil then
        troupe:delete(q.venu)
        q.venu = nil
    end
    for _, w in q.la do
        troupe:delete(w.p)
    end
    q.la = {}
    local i = table.find(tous, q)
    if i ~= nil then
        table.remove(tous, i)
    end
end
function Preteur.fermer()
    for _, q in table.clone(tous) do
        Preteur.finir(q)
    end
end

local function encore(q: Pret, pourquoi: string?)
    if q.venu ~= nil then
        troupe:delete(q.venu)
        q.venu = nil
    end
    if pourquoi ~= nil then
        q.log(string.format("prêteur, essai %d : %s", q.essais, pourquoi))
    end
    q.etape, q.t = "attente", if q.essais % 12 == 0 or (pourquoi ~= nil and q.essais % 3 == 0) then -30 else -0.1
end
local function suivre(q: Pret, dt: number, x: number, y: number, z: number)
    q.t += dt
    if q.etape == "catalogue" then
        if q.t > 1 then
            q.t = 0
            for _, k in q.habits do
                if k.corps ~= true and not connu(k.kit) then
                    q.etape, q.pret = "attente", false
                    q.log(string.format("prêteur : %08X oublié par le jeu, on en cherche un", k.kit % 4294967296))
                    return
                end
            end
        end
        return
    end
    for i = #q.la, 1, -1 do
        if not existe(q.la[i].p) then
            table.remove(q.la, i)
            q.log("prêteur : le jeu en a retiré un")
            if q.etape == "la" then
                q.etape, q.t, q.pret = "attente", 0, false
            end
        end
    end
    if q.etape == "attente" and q.t > 0 then
        q.etape, q.t, q.essais = "venue", 0, q.essais + 1
        local essai = q.essais
        troupe:spawn_async({ model = q.modele, x = x, y = y, z = z + 7, heading = 0, search_radius = 3, timeout_ms = 6000, snap_ground = false,
            visible = false, invincible = true, block_non_temp_events = true, mission_entity = true, behavior = "none" }, function(p: string?, err: string?)
            if p ~= nil then
                appel("ENTITY::SET_ENTITY_VISIBLE", "h,b->", p, false)
                appel("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p, true)
            end
            if q.fini or q.etape ~= "venue" or q.essais ~= essai then
                if p ~= nil then
                    troupe:delete(p)
                end
            elseif p == nil then
                encore(q, "pas venu, " .. tostring(err))
            else
                q.venu, q.etape, q.t = p, "lecture", 0
            end
        end)
    elseif q.etape == "venue" and q.t > 9 then
        encore(q, "pas venu à temps")
    elseif q.etape == "lecture" and q.t > 0.5 then
        local p = q.venu :: string
        local l = if existe(p) then Tenue.lire(p) else nil
        if l == nil then
            if q.t > 4 then
                encore(q, "tenue illisible")
            end
            return
        end
        local w: Porteur = { p = p, kits = {} }
        for _, k in l do
            w.kits[k.kit] = true
        end
        local avant = #manque(q)
        table.insert(q.la, w)
        local reste = manque(q)
        if #reste == avant and avant > 0 then
            table.remove(q.la) -- il n'apporte rien : un autre
        else
            q.venu = nil
        end
        if #reste == 0 then
            q.pret, q.etape, q.t = true, "la", 0
            q.log(string.format("prêteur : toutes les pièces, %d personne(s) après %d venue(s)", #q.la, q.essais))
        else
            if q.essais % 4 == 0 then
                local s = ""
                for _, k in reste do
                    s ..= string.format(" %08X", k % 4294967296)
                end
                q.log(string.format("prêteur : %d venues, il manque%s", q.essais, s))
            end
            encore(q, nil)
        end
    end
end
function Preteur.avancer(dt: number, x: number?, y: number, z: number)
    troupe:tick(dt)
    if x == nil then
        return
    end
    for _, q in table.clone(tous) do
        suivre(q, dt, x, y, z)
    end
end
return Preteur
