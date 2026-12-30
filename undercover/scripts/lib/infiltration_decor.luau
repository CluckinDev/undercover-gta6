--!strict
-- Les animations du décor (mur où s'adosser, banc, rambarde...) : les points que le jeu réserve aux passants. On ne fait que les lire ; c'est
-- le jeu qui choisit l'animation et y amène le personnage. Signatures lues dans le jeu le 30/12 (1.0.2.1).
local Decor = {}
local RAYON = 4.0 -- m
local HAUTEUR = 1.3

local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end
export type Point = { id: string, x: number, y: number, z: number }
local refuses: { [string]: boolean } = {} -- points où le personnage n'a rien fait
local n_refuses = 0

-- Même liste que celle des personnes proches : un en-tête de 0x28 octets, puis 16 octets par point.
function Decor.points(x: number, y: number, z: number): { string }
    local res: { string } = {}
    local sortie = buffer.create(16)
    local ok, n = appel("TASK::GET_SCENARIO_POINTS_IN_AREA", "v3,f32,buf->i32", x, y, z, RAYON, sortie)
    if not ok or type(n) ~= "number" or n <= 0 then
        return res
    end
    local a = buffer.readu32(sortie, 0) + buffer.readu32(sortie, 4) * 4294967296
    local tete = if a > 0x10000 and a < 0x7FFFFFFFF000 then vise.memory.read(a, 0x28) else nil
    if tete == nil or buffer.len(tete) < 0x28 or buffer.readu32(tete, 0x10) ~= 16 then
        return res
    end
    local m = math.min(buffer.readu32(tete, 8), 32)
    local l = if m > 0 then vise.memory.read(a + 0x28, m * 16) else nil
    if l == nil or buffer.len(l) < m * 16 then
        return res
    end
    for i = 0, m - 1 do
        table.insert(res, buffer.readstring(l, i * 16, 16))
    end
    return res
end
-- Le point libre le plus proche, ou rien.
function Decor.proche(x: number, y: number, z: number): Point?
    local mieux: Point?, d2 = nil, RAYON * RAYON
    for _, id in Decor.points(x, y, z) do
        if refuses[id] then
            continue
        end
        local oka, actif = appel("TASK::_IS_SCENARIO_POINT_ACTIVE", "h->b", id)
        local oko, pris = appel("TASK::_IS_SCENARIO_OCCUPIED", "h,b->b", id, true)
        if not oka or actif ~= true or not oko or pris ~= false then
            continue
        end
        local okc, px, py, pz = appel("TASK::_SCENARIO_POINT_GET_COORDS", "h,b->v3", id, true)
        if okc and type(px) == "number" and math.abs(pz - z) < HAUTEUR then
            local q = (px - x) ^ 2 + (py - y) ^ 2
            if q < d2 then
                mieux, d2 = { id = id, x = px, y = py, z = pz }, q
            end
        end
    end
    return mieux
end
-- Ce point-là, désigné au jeu (TASK_USE_SCENARIO_POINT). Forme lue dans le jeu le 30/12 ; mêmes valeurs que le départ sur place d'Animations.
function Decor.utiliser(ped: string, p: Point): boolean
    appel("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
    return (appel("TASK::TASK_USE_SCENARIO_POINT", "h,h,u32,i32,b,b,u32,b,f32,b,b->", ped, p.id, 0, -1, true, false, 0, false, -1.0, false, false))
end
-- Si rien ne se passe : la recette du mod Animations, qui marche en jeu ; le jeu cherche lui-même autour de vous.
function Decor.chercher(ped: string, x: number, y: number, z: number): boolean
    appel("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
    return (appel("TASK::TASK_USE_NEAREST_SCENARIO_TO_COORD", "h,v3,f32,i32,b,b,b,b->", ped, x, y, z, 5.0, -1, true, false, false, false))
end
function Decor.refuser(p: Point)
    if n_refuses > 200 then
        table.clear(refuses)
        n_refuses = 0
    end
    refuses[p.id] = true
    n_refuses += 1
end
return Decor
