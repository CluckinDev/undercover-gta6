--!strict
-- Undercover : prendre les vêtements de quelqu'un à terre (mort ou assommé, du même sexe) et se faire passer pour lui.
--
-- * Près d'un corps, l'invite du jeu « TAKE CLOTHES ». Vous gardez votre tête, vos cheveux et vos tatouages.
-- * Les gens du même métier ou de la même bande vous prennent pour l'un des leurs ; leurs lieux vous sont ouverts.
-- * Mais ils se connaissent : trop près, trop longtemps, sous leurs yeux, ils se méfient. Leurs chefs, plus vite et de plus
--   loin. Courir, s'accroupir ou sortir une arme aggrave ; marcher normalement et passer dans leur dos aide.
-- * Démasqué : la police vous recherche, une bande ou un vigile vous attaque. La tenue est grillée, il en faut une autre.
-- * Vos habits restent là où vous vous êtes changé (invite « TAKE YOUR CLOTHES BACK ») ; une garde-robe marche aussi.
-- * « Nearby spot » du mod Animations : installé dans le décor, on vous soupçonne moins. Et changez-vous sans témoin.
-- * Rien pendant les missions. Pas de message ni d'affichage maison : l'invite et la jauge du jeu, et les gens qui se tournent vers vous.
--
-- Script VISE (Luau). GPL-3.0-or-later.

local Prompt = require("prompt_helpers")
local Liste = require("invite_liste")
local Transition = require("infiltration_transition")
local Sac: any = require("infiltration_sac")
Sac.coffre = require("infiltration_coffre") -- rangé ici : Luau limite le nombre de variables du script
local DOUBLES = require("infiltration_doubles")
local NpcDirector = require("npc_director")
local Tenue = require("infiltration_tenue")
local MODELES = require("infiltration_modeles")
local LIEUX = require("infiltration_lieux")
local Jauge = require("infiltration_jauge")
local Preteur = require("infiltration_preteur")
local Portee = require("infiltration_portee")
local Collection = require("infiltration_collection")
Preteur.temoins = Portee.temoins

local function log(m: string)
    vise.log(string.sub("infiltration: " .. m, 1, 320))
end
if not vise.native.available() then
    log("pas de jeu ici : rien à faire")
    return
end
local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end
local function vrai(nom: string, sig: string, ...: any): boolean
    local ok, r = appel(nom, sig, ...)
    return ok and r == true
end
local function nombre(nom: string, sig: string, ...: any): number
    local ok, r = appel(nom, sig, ...)
    return if ok and type(r) == "number" then r else 0
end
local function u32(n: number): number
    return bit32.band(n, 0xFFFFFFFF)
end

-- Réglages ------------------------------------------------------------------------------------------
local PORTEE = 1.9 -- m du corps pour l'invite
-- « TAKE CLOTHES » sous « PICK UP » et « LOOT ». Le jeu n'accroche que deux invites au même os : la nôtre est
-- posée juste en dessous, vue de la caméra, sur un objet invisible qui suit à chaque image. Même famille de réglages que LOOT, sur Carré, grâce aux variantes du jeu.
local MODELE_CORPS = 0x4B43269E
local VARIANTES_CORPS = { 0x3D43DBCB, 0xDA9040A2, 0xC489216E }
local JAMBES = { 0xAF6F89C0, 0xD1BD2D01, 0x3314F242 } -- SKEL_L_Calf (genou), SKEL_R_Calf, SKEL_L_Thigh ; PICK UP et LOOT sont au torse
-- Refusée par le jeu : la liste d'actions, en bas à droite.
local CROIX_LISTE = 0x5181713D -- INPUT_CONTEXT_A : vu sur Croix, sans viser personne
local PRES, MOYEN, LOIN = 1.6, 3.2, 6.0 -- m : distances d'un collègue
local HAUSSE_PRES, HAUSSE_MOYEN, HAUSSE_LOIN = 0.30, 0.13, 0.04 -- soupçon par seconde (démasqué à 1)
local CHEF, CHEF_LOIN = 2.2, 10.0 -- un chef se méfie plus vite, et de plus loin
local COURSE, ACCROUPI, ARME, VISE_ARME = 0.20, 0.10, 0.25, 1.2 -- s'ajoutent, à moins de VUE_ACTE
local VUE_ACTE = 14.0 -- m
local MARCHE = 0.6 -- marcher normalement : le soupçon monte moins vite
local BAISSE = 0.07 -- par seconde, quand il ne vous voit plus
local DOS = 0.03 -- tout près dans son dos : il sent quelqu'un
local ANGLE = 95.0 -- degrés de chaque côté de son corps : il tourne la tête (65 avant le 2/1/2027, trop indulgent)
local VUE_CORPS, ALERTE_S = 10.0, 90.0 -- un collègue voit le corps : tous se méfient deux fois plus pendant ce temps
local VU_CHANGER = 20.0 -- m : un collègue qui vous voit prendre la tenue
local REGARDE, PREVIENT = 0.4, 0.75 -- il vous dévisage ; dernier avertissement
local AUCUN = string.rep("\0", 16)
local RESPECT, NEUTRE = 1, 3 -- relations du jeu : 0 compagnon … 5 haine

-- Métiers -------------------------------------------------------------------------------------------
type Metier = { genre: string, souche: string, chef: boolean }
local PAR_MODELE: { [string]: Metier } = {}
local LISTE: { [string]: { string } } = {} -- genre -> modèles, pour les essais
for _, r in MODELES do
    local m = { genre = r[1], souche = r[2], chef = r[3] }
    for nom in string.gmatch(r[4], "%S+") do
        PAR_MODELE[string.upper(vise.mm3_64(nom))] = m
        LISTE[m.genre] = LISTE[m.genre] or {}
        table.insert(LISTE[m.genre], nom)
    end
end
local TEXTES: { [string]: { string } } = { -- nom de la tenue, puis ce qu'elle permet
    police = { "Police uniform", "Officers will take you for one of them." },
    security = { "Security uniform", "The guards will take you for one of them." },
    medic = { "Medic uniform", "Medical staff will take you for one of them." },
    fire = { "Fire uniform", "Firefighters will take you for one of them." },
    construction = { "Work clothes", "The crew will take you for one of them." },
    military = { "Military uniform", "The troops will take you for one of them." },
    staff = { "Staff clothes", "Coworkers will take you for one of them." },
    gang = { "Gang clothes", "Their crew will take you for one of them." },
    prisoner = { "Prison clothes", "That will not help you much outside." },
    civil = { "Someone else's clothes", "Nobody will know you by your outfit." },
}
-- Ceux dont la bande ou le service entier vous respecte ; pour les autres, seul leur lieu de travail s'ouvre.
local CORPORATION: { [string]: boolean } = { gang = true, police = true, security = true, medic = true, fire = true, construction = true, military = true }
local PARTOUT: { [string]: boolean } = { police = true, medic = true, fire = true, construction = true, military = true } -- un collègue où qu'il travaille
local ATTAQUE: { [string]: boolean } = { gang = true, security = true, military = true }

-- Outils --------------------------------------------------------------------------------------------
local function joueur(): string?
    local ok, ped = appel("PLAYER::PLAYER_PED_ID", "->h")
    return if ok and type(ped) == "string" and ped ~= AUCUN then ped else nil
end
local function existe(h: string): boolean
    return vrai("ENTITY::DOES_ENTITY_EXIST", "h->b", h)
end
local function position(e: string): (number?, number, number)
    local ok, x, y, z = appel("ENTITY::GET_ENTITY_COORDS", "h,b->v3", e, true)
    if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then
        return x, y, z
    end
    return nil, 0, 0
end
-- Aucun message à l'écran : la jauge et les réactions des gens suffisent. Journal seulement.
local function notifier(texte: string)
    log("message : " .. texte)
end
local function en_mission(): boolean
    local f = (vise :: any).gameui.mission_flag
    if type(f) ~= "function" then
        return false
    end
    local ok, v = pcall(f)
    return ok and v == true
end
local function etoiles(ped: string): number
    return nombre("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped)
end
local function qui(): number
    local ok, i = appel("PLAYER::GET_PLAYER_INDEX", "->i32")
    return if ok then u32(nombre("PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", i)) else 0
end
local function modele_de(p: string): any
    local ok, m = appel("ENTITY::GET_ENTITY_MODEL", "h->u64", p)
    return if ok then m else nil
end
local function en_vehicule(p: string): boolean
    return vrai("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", p, false, false, false)
end
local function numero_os(nom: string): number
    local h = vise.joaat(nom)
    return if h >= 0x80000000 then h - 0x100000000 else h
end
local OS_TETE, OS_BASSIN = numero_os("SKEL_Head"), numero_os("SKEL_Pelvis")

local invisible: string? = nil -- le personnage dont on lit la tenue : il ne voit rien et ne compte pas
local function autour(ped: string): { string }
    local res: { string } = {}
    local sortie = buffer.create(64)
    if not appel("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", ped, sortie, -1) then
        return res
    end
    local a = buffer.readu32(sortie, 0) + buffer.readu32(sortie, 4) * 4294967296
    local tete = if a > 0x10000 and a < 0x7FFFFFFFF000 then vise.memory.read(a, 0x28) else nil
    if tete == nil or buffer.len(tete) < 0x28 or buffer.readu32(tete, 0x10) ~= 16 then
        return res
    end
    local n = math.min(buffer.readu32(tete, 8), 64)
    local l = if n > 0 then vise.memory.read(a + 0x28, n * 16) else nil
    if l == nil or buffer.len(l) < n * 16 then
        return res
    end
    for i = 0, n - 1 do
        local h = buffer.readstring(l, i * 16, 16)
        if h ~= AUCUN and h ~= ped and h ~= invisible and not Preteur.est(h) then
            table.insert(res, h)
        end
    end
    return res
end

-- Couché pour de bon : la tête à la hauteur du bassin. « A été assommé » reste vrai une fois la personne relevée.
local function couche(p: string): boolean
    local ok, _, _, zt = appel("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", p, OS_TETE, 0.0, 0.0, 0.0)
    local ok2, _, _, zb = appel("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", p, OS_BASSIN, 0.0, 0.0, 0.0)
    return ok and ok2 and type(zt) == "number" and type(zb) == "number" and zt - zb < 0.35
end
local function a_terre(p: string): boolean
    if vrai("ENTITY::IS_ENTITY_DEAD", "h->b", p) then
        return true
    end
    return (vrai("PED::WAS_PED_KNOCKED_OUT", "h->b", p) or vrai("PED::IS_PED_INCAPACITATED", "h->b", p)
        or vrai("PED::_IN_DOWNED_MOTION_STATE", "h->b", p)) and couche(p)
end

-- Pour l'invite « TAKE CLOTHES » seulement.
-- Seulement les morts et les assommés. Mort : tout de suite. Assommé : après 1,5 s couché sans bouger.
-- IS_PED_INCAPACITATED ne sert pas : vrai aussi pour quelqu'un de conscient qui vient d'être projeté.
-- « A été assommé » ne compte plus pour qui s'est relevé depuis.
local ATTENTE_KO = 1.5 -- s
type Chute = { vu: number, depuis: number, debout: number?, reveille: boolean, x: number, y: number, dit: boolean }
local chutes: { [string]: Chute } = {}
local horloge = 0.0 -- s, avance à chaque image
local function hors_combat(p: string): boolean
    local t = horloge
    local c = chutes[p]
    local mort = vrai("ENTITY::IS_ENTITY_DEAD", "h->b", p)
    local ko = vrai("PED::WAS_PED_KNOCKED_OUT", "h->b", p)
    if not (mort or ko) then
        chutes[p] = nil
        return false
    end
    local x, y = position(p)
    if x == nil then
        return false
    end
    if c == nil then
        for q, v in chutes do
            if t - v.vu > 60 then
                chutes[q] = nil
            end
        end
        c = { vu = t, depuis = t, debout = nil, reveille = false, x = x, y = y, dit = false }
        chutes[p] = c
    end
    local trou = t - c.vu > 1
    c.vu = t
    if not mort then
        if not couche(p) then
            c.debout = if trou then t else c.debout or t
            c.reveille = c.reveille or t - (c.debout :: number) > 1.5
            c.depuis, c.dit = t, false
            return false
        end
        c.debout = nil
        if trou or (x - c.x) ^ 2 + (y - c.y) ^ 2 > 0.15 ^ 2 then
            c.depuis, c.x, c.y = t, x, y
        end
        if c.reveille or t - c.depuis < ATTENTE_KO then
            return false
        end
    end
    if not c.dit then
        c.dit = true
        log(string.format("corps retenu pour l'invite : %s, couché depuis %.1f s", if mort then "mort" else "assommé", t - c.depuis))
    end
    return true
end

-- Personnages au modèle inconnu : leur groupe dit parfois pour qui ils travaillent (noms retrouvés par la fouille du 26/12).
local PAR_GROUPE: { [number]: Metier } = {}
for nom, m in { rel_guard = { "security", "security" }, rel_construction = { "construction", "construction" },
    rel_gang_kingfishers = { "gang", "kingfishers" }, rel_gang_final_chapter = { "gang", "finalchapter" },
    rel_gang_san_4_san = { "gang", "san4san" }, rel_gang_ptt = { "gang", "ptt" } } do
    PAR_GROUPE[u32(vise.joaat(nom))] = { genre = m[1], souche = m[2], chef = false }
end
local POLICES = { 0x3F0DC507, 0x639CCD75 } -- factions de la police : ses postes et ses fourrières

-- Gangs où l'on peut se faire passer pour un des leurs. Les autres, San4San et PTT compris : de simples habits.
local INFILTRABLES: { [string]: boolean } = { m7mara = true, guardia = true, polillanegra = true, finalchapter = true, kingfishers = true, koltandassoc = true }
-- Ce qui ouvre un lieu : le métier, et pour un gang sa propre tenue seulement.
local function cle_tenue(genre: string, souche: string): string
    return if genre == "gang" then "gang:" .. souche else genre
end
type Info = { modele: string, genre: string, souche: string, chef: boolean, groupe: number, faction: number }
local infos: { [string]: Info } = {}
local n_infos = 0
local function info(p: string): Info
    local i = infos[p]
    if i ~= nil then
        return i
    end
    local ok, m = appel("ENTITY::GET_ENTITY_MODEL", "h->u64", p)
    local modele = if ok and type(m) == "string" then string.upper(m) else ""
    local groupe = u32(nombre("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", p))
    local r = PAR_MODELE[modele] or PAR_GROUPE[groupe]
    local genre, souche, chef = "civil", "civil", false
    if r ~= nil then
        genre, souche, chef = r.genre, r.souche, r.chef
        if genre == "gang" and not INFILTRABLES[souche] then -- leurs habits ne sont que des habits
            genre, souche, chef = "civil", "civil", false
        end
    elseif vrai("PED::_IS_PED_A_COP", "h->b", p) then
        genre, souche = "police", "police"
    end
    i = { modele = modele, genre = genre, souche = souche, chef = chef,
        groupe = groupe,
        faction = u32(nombre("ENTITY::_GET_ENTITY_FACTION", "h->u32", p)) }
    if n_infos > 400 then -- les passants défilent : on repart de zéro de temps en temps
        table.clear(infos)
        n_infos = 0
    end
    infos[p] = i
    n_infos += 1
    return i
end

-- État ----------------------------------------------------------------------------------------------
type Deguisement = { trouvee: string?, preteur: any?, tenue_de: any?, modele: any?, genre: string, souche: string, groupe: number, faction: number, habits: any, propres: any, copie: number?, mise: number?, otee: boolean?,
    qui: number, grille: boolean, x: number, y: number, z: number, corps: string?, age: number }
local d: Deguisement? = nil
-- « trouvee » : une tenue à vous (Leonida Outfitters, garde-robe) reconnue sur vous. Rien à rendre, rien à remettre : le mod ne touche pas à vos habits.
Portee.GRILLEE_S = 2880 -- démasqué dedans : ce métier la connaît encore deux jours du jeu, même si vous l'ôtez
local ailleurs: { [number]: Deguisement } = {} -- celui de l'autre personnage, pendant que vous jouez celui-ci
local pris: { [string]: boolean } = {} -- corps déjà dépouillés
local refus: { [string]: string } = {} -- corps qui ne donnent rien, et pourquoi
local soupcons: { [string]: { n: number, regarde: boolean, prevenu: boolean, vu_s: number?, garde: number? } } = {}
local alerte = 0.0
local message_t = 0.0

local function ranger()
    local e = d
    if e == nil or e.trouvee ~= nil then -- reconnue de nouveau au chargement
        vise.storage.remove("deguisement")
        return
    end
    vise.storage.set("deguisement", { genre = e.genre, souche = e.souche, groupe = string.format("%08X", e.groupe),
        faction = string.format("%08X", e.faction), habits = Tenue.ecrire(e.habits), propres = Tenue.ecrire(e.propres),
        tenue_de = e.tenue_de, qui = string.format("%08X", e.qui), grille = e.grille, x = e.x, y = e.y, z = e.z })
end

local REGARD_DICO, REGARD_CLIP = vise.joaat("gameplay@gestures@common"), vise.joaat("inquisitive_look_001")
-- Relations et lieux --------------------------------------------------------------------------------
local role: { moi: number, ped: string, groupes: { [number]: { number } }, factions: { [number]: boolean }, oublier: boolean? }? = nil
local function respecter(ped: string, p: string?, groupe: number)
    local r = role
    if r == nil or groupe == 0 or groupe == r.moi or r.groupes[groupe] ~= nil then
        return
    end
    local vers, de = NEUTRE, NEUTRE
    if p ~= nil then
        local ok, a = appel("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "h,h->i32", p, ped)
        local ok2, b = appel("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "h,h->i32", ped, p)
        vers = if ok and type(a) == "number" and a >= 0 and a <= 5 then a else NEUTRE
        de = if ok2 and type(b) == "number" and b >= 0 and b <= 5 then b else NEUTRE
    end
    r.groupes[groupe] = { vers, de }
    appel("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", RESPECT, groupe, r.moi)
    appel("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", RESPECT, r.moi, groupe)
    log(string.format("groupe %08X : vous êtes des leurs (avant : %d / %d)", groupe, vers, de))
end
-- Le jeu (ou un autre mod) peut remettre la haine d'origine pendant le déguisement : relu de temps en temps, rétabli, et dit au journal.
Portee.relations_vues = {}
function Portee.tenir_relation(ped: string, p: string, groupe: number)
    local r = role
    if r == nil or r.groupes[groupe] == nil or groupe == r.moi or horloge - (Portee.relations_vues[groupe] or -9) < 1 then
        return
    end
    Portee.relations_vues[groupe] = horloge
    local ok, a = appel("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "h,h->i32", p, ped)
    if ok and type(a) == "number" and a > RESPECT and a <= 5 then
        local n = (Portee.relations_dites or 0) + 1
        Portee.relations_dites = n
        if n <= 10 then
            log(string.format("groupe %08X : relation %d malgré le déguisement, respect redemandé", groupe, a))
        end
        appel("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", RESPECT, groupe, r.moi)
        appel("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", RESPECT, r.moi, groupe)
    end
end
-- Changer de personnage : celui qu'on laisse sur place, déguisé, reste un des leurs. Avant la 0.6.8 tout était remis comme avant, et les
-- gens du lieu s'en prenaient à lui pendant votre absence (Casa Guardia, 2/1/2027).
Portee.laisse = nil
function Portee.laisser(r: any)
    local groupes = {}
    for g, avant in r.groupes do
        groupes[g] = avant
    end
    Portee.laisse = { ped = r.ped, groupes = groupes, factions = r.factions, avant = {}, moi = nil, t = 0 }
    log("celui que vous laissez garde son déguisement")
end
function Portee.reprendre_laisse(pourquoi: string)
    local l = Portee.laisse
    Portee.laisse = nil
    if l == nil then
        return
    end
    for g, a in l.avant do
        appel("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", a[1], g, l.moi)
        appel("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", a[2], l.moi, g)
    end
    if existe(l.ped) then
        for f in l.factions do
            appel("LAW::_BLOCK_ENTITY_CRIMES_FOR_FACTION", "h,u32,b->", l.ped, f, false)
        end
    end
    log("personnage laissé : relations remises (" .. pourquoi .. ")")
end
function Portee.veiller(ped: string, pas: number)
    local l = Portee.laisse
    if l == nil then
        return
    end
    if l.ped == ped or not existe(l.ped) then
        Portee.reprendre_laisse(if l.ped == ped then "vous y revenez" else "il n'est plus là")
        return
    end
    l.t += pas
    if l.t < 1 then
        return
    end
    l.t = 0
    local moi = u32(nombre("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", l.ped))
    if moi == 0 or moi == l.moi or moi == u32(nombre("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", ped)) then
        return -- même groupe que vous : on n'ouvre pas les portes au personnage sans déguisement
    end
    l.moi, l.avant = moi, {}
    for g, avant in l.groupes do
        l.avant[g] = avant -- les deux héros partent des mêmes relations avec les gangs
        appel("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", RESPECT, g, moi)
        appel("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", RESPECT, moi, g)
        log(string.format("personnage laissé : groupe %08X le prend toujours pour un des leurs", g))
    end
end
-- Ce que la police sait de vous, selon le jeu : 3 = elle vous reconnaît (à votre identité, à votre apparence), 1 = non.
function Portee.reconnu(ped: string): (number, number)
    return nombre("LAW::_GET_RECOGNITION_STATE_FOR_PED_IDENTITY", "h,u32,b,b,b->i32", ped, 0, true, true, true),
        nombre("LAW::_GET_RECOGNITION_STATE_FOR_PED_APPEARANCE", "h,u32,b,b,b->i32", ped, 0, true, true, true)
end
local function ouvrir(ped: string, faction: number)
    local r = role
    if r == nil or faction == 0 or r.factions[faction] then
        return
    end
    r.factions[faction] = true
    if r.oublier then
        appel("LAW::_ABSOLVE_PED_RECOGNITION", "h,u32,h->", ped, faction, AUCUN)
    end
    appel("LAW::_BLOCK_ENTITY_CRIMES_FOR_FACTION", "h,u32,b->", ped, faction, true)
    log(string.format("faction %08X : ses lieux vous sont ouverts", faction))
end
-- Garder la méfiance du jeu telle quelle, mais avec des collègues qui perçoivent moins loin, comme si vous étiez plus
-- loin d'eux. PED::_SET_SENSES_RANGE_MULTIPLIER "h,f32->b" ; -1 = réglage d'origine (lu chez les 140 personnes alentour).
local PORTEES = { 0.25, 0.4, 0.15 }
local portee = 1
-- Méfiance d'un collègue qui vous voit de face, par seconde. La tenue lève
-- l'intrusion du jeu : sans ceci, plus rien ne monte. Passer devant lui se voit sur la jauge ; rester sous son nez vous trahit.
local ECHELLE = { 1.0, 1.5, 0.6 } -- distances : normal, sévère, indulgent
-- m, soupçon par seconde ; entre deux points, la valeur glisse (1/1/2027 : plus de sauts à 2, 4 et 7 m).
local REGARDS = { { 1.0, 0.25 }, { 3.0, 0.13 }, { 5.0, 0.07 }, { 8.0, 0.0 } }
-- Droit dans les yeux, il vous remarque plus vite que du coin de l'œil ; un simple coup d'œil ne suffit pas ; une fois intrigué, il n'oublie pas
-- dès qu'il tourne la tête ; et collé dans son dos, il finit par sentir quelqu'un.
local REGARD = { net = 25.0, franc = 1.1, coin = 0.35, reaction = 0.5, oubli = 4.0, dos = 1.5 }
local function regard_de_face(dist: number, angle: number): number
    local x = dist / ECHELLE[portee]
    local v, avant = REGARDS[1][2], REGARDS[1]
    for _, p in REGARDS do
        if x > avant[1] then
            v = avant[2] + (p[2] - avant[2]) * math.clamp((x - avant[1]) / math.max(p[1] - avant[1], 0.01), 0, 1)
        end
        if x <= p[1] then
            break
        end
        avant = p
    end
    local k = math.clamp((angle - REGARD.net) / (ANGLE - REGARD.net), 0, 1)
    return v * (REGARD.franc + (REGARD.coin - REGARD.franc) * k)
end
local sourds: { [string]: boolean } = {} -- ceux dont la portée est réduite
local function assourdir(p: string)
    if sourds[p] then
        return
    end
    sourds[p] = true
    local avant = nombre("PED::_GET_PED_SEEING_RANGE", "h->f32", p)
    local ok, fait = appel("PED::_SET_SENSES_RANGE_MULTIPLIER", "h,f32->b", p, PORTEES[portee])
    log(string.format("perception réduite à %d %% (%s, %s ; vue %.0f -> %.0f m)", PORTEES[portee] * 100, tostring(ok), tostring(fait), avant,
        nombre("PED::_GET_PED_SEEING_RANGE", "h->f32", p)))
end
vise.exports.provide("infiltration.sourd", function(p: string): boolean
    return sourds[p] == true
end)
local function rendre_sens()
    for p in sourds do
        if existe(p) then
            appel("PED::_SET_SENSES_RANGE_MULTIPLIER", "h,f32->b", p, -1.0)
        end
    end
    table.clear(sourds)
end
vise.exports.provide("infiltration.portee", function(): boolean
    portee = portee % #PORTEES + 1
    rendre_sens() -- repris au passage suivant avec la nouvelle portée
    log(string.format("méfiance des collègues : %s (perception %d %%)", ({ "normale", "sévère", "indulgente" })[portee], PORTEES[portee] * 100))
    return true
end)
local function finir_role(pourquoi: string)
    local r = role
    if r == nil then
        return
    end
    role = nil
    rendre_sens()
    Jauge.montrer("tenue", {})
    for g, avant in r.groupes do
        appel("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", avant[1], g, r.moi)
        appel("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", avant[2], r.moi, g)
    end
    local laisse = pourquoi == "autre personnage" and existe(r.ped) and r.ped ~= joueur()
    if laisse then
        Portee.reprendre_laisse("un autre prend sa place")
        Portee.laisser(r)
    elseif existe(r.ped) then
        for f in r.factions do
            appel("LAW::_BLOCK_ENTITY_CRIMES_FOR_FACTION", "h,u32,b->", r.ped, f, false)
        end
    end
    table.clear(soupcons)
    log("relations et lieux remis comme avant : " .. pourquoi)
end
local function commencer_role(ped: string, e: Deguisement)
    for _, dico in { REGARD_DICO, vise.joaat("gameplay@gestures@common@gender@cops@standing"), vise.joaat("gameplay@gestures@amb@male@street@shover@standing") } do
        appel("STREAMING::REQUEST_ANIM_DICT", "u32->", dico) -- prêts avant d'en avoir besoin
    end
    role = { moi = u32(nombre("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", ped)), ped = ped, groupes = {}, factions = {} }
    if CORPORATION[e.genre] and e.corps ~= nil and existe(e.corps) then
        respecter(ped, e.corps, e.groupe)
    end
    -- Un signalement donné avant de vous changer ne vaut plus : vous n'avez plus cette apparence. Une identité connue, elle, le reste.
    if e.genre == "police" and role ~= nil then
        local identite, apparence = Portee.reconnu(ped)
        role.oublier = apparence == 3 and identite ~= 3 and etoiles(ped) < 1
        log(string.format("signalement : identité %d, apparence %d%s", identite, apparence, if role.oublier then ", ancienne apparence oubliée" else ""))
    end
    if e.genre ~= "civil" and e.genre ~= "prisoner" then
        ouvrir(ped, e.faction)
        if e.genre == "police" then
            for _, f in POLICES do
                ouvrir(ped, f)
            end
        end
    end
end
-- Le lieu où vous êtes, s'il est connu : la bonne tenue y est à sa place, et tous ceux qui y travaillent vous prennent pour un des leurs.
type Lieu = { nom: string, x: number, y: number, r: number, tenues: { [string]: boolean }, liste: { string }, souche: string }
local lieux: { Lieu } = {}
for _, l in LIEUX do
    local liste: { string } = {}
    for _, t in string.split(l[5], " ") do
        if t ~= "gang" then
            table.insert(liste, t)
        elseif INFILTRABLES[l[6]] then
            table.insert(liste, cle_tenue(t, l[6]))
        end
    end
    if #liste > 0 then
        local n = { nom = l[1], x = l[2], y = l[3], r = l[4], tenues = {}, liste = liste, souche = l[6] }
        for _, t in liste do
            n.tenues[t] = true
        end
        table.insert(lieux, n)
    end
end
local lieu: Lieu? = nil
type Zone = { nom: string, x: number, y: number, tenues: { [string]: boolean } }
local zones_ici: { string } = {} -- zones interdites du jeu où vous êtes (voir dire_acces)
local zone_de: { [string]: Zone } = {}
local lieu_dit: { [string]: boolean } = {}
local function admis(genre: string, souche: string, l: Lieu): boolean
    return l.tenues[cle_tenue(genre, souche)] == true
end
local NOMS_TENUE: { [string]: string } = { police = "police uniform", security = "security uniform", staff = "staff outfit", medic = "medic uniform", fire = "fire uniform",
    construction = "work clothes", military = "military uniform", prisoner = "prison clothes" }
local function suivre_lieu(ped: string, e: Deguisement?)
    local x, y = position(ped)
    local ici: Lieu? = nil
    local mieux = 1.0
    if x ~= nil then
        for _, l in lieux do
            local part = math.sqrt((x - l.x) ^ 2 + (y - l.y) ^ 2) / l.r
            if part < mieux then
                ici, mieux = l, part
            end
        end
        for _, id in zones_ici do -- la zone du jeu l'emporte sur le cercle
            local z = zone_de[id]
            for _, l in lieux do
                if z ~= nil and l.x == z.x and l.y == z.y then
                    ici = l
                end
            end
        end
    end
    if ici == lieu then
        return
    end
    lieu = ici
    if ici == nil or e == nil or role == nil then
        return
    end
    local bon = admis(e.genre, e.souche, ici)
    log(string.format("lieu : %s (%s)", ici.nom, if bon then "tenue à sa place" else "tenue déplacée"))
    local cle = ici.nom .. (if bon then "+" else "-")
    if lieu_dit[cle] then
        return
    end
    lieu_dit[cle] = true
    if bon then
        notifier(ici.nom .. ": you look like you belong here.")
    elseif e.genre ~= "civil" then
        notifier(string.format("%s: a %s would work better here.", ici.nom, NOMS_TENUE[ici.liste[1]] or "different outfit"))
    end
end

local function collegue(e: Deguisement, i: Info): boolean
    local l = lieu
    if l ~= nil and i.genre ~= "civil" and i.genre ~= "prisoner" and admis(e.genre, e.souche, l) and admis(i.genre, i.souche, l) then
        return true
    end
    if e.genre == "civil" or e.genre == "prisoner" or i.genre ~= e.genre then
        return false
    end
    if e.genre == "gang" then
        return i.souche == e.souche
    end
    return PARTOUT[e.genre] == true or i.souche == e.souche or (i.faction ~= 0 and i.faction == e.faction)
end

-- Fin du déguisement (vos habits, une garde-robe, une nouvelle partie).
local function quitter(pourquoi: string)
    finir_role(pourquoi)
    if d ~= nil then
        Tenue.rendre(d.copie)
        Preteur.finir(d.preteur)
        d = nil
        ranger()
        log("déguisement terminé : " .. pourquoi)
    end
end

local fondu: { t: number, installe: boolean }? = nil -- la pose « Nearby spot » du mod Animations, tant que vous êtes déguisé
local function cesser_pose(ped: string)
    if fondu ~= nil then
        fondu = nil
        appel("TASK::CLEAR_PED_TASKS", "h,b->", ped, false)
    end
end

-- Démasqué ------------------------------------------------------------------------------------------
local function voit(p: string, ped: string, portee: number): (boolean, number, boolean, number)
    local px, py, pz = position(p)
    local jx, jy, jz = position(ped)
    if px == nil or jx == nil then
        return false, 999, false, 180
    end
    local dx, dy = jx - px, jy - py
    local plat = math.sqrt(dx * dx + dy * dy)
    local dist = math.sqrt(plat * plat + (jz - pz) ^ 2)
    if dist > portee or math.abs(jz - pz) > 2.5 then
        return false, dist, false, 180
    end
    local cap = nombre("ENTITY::GET_ENTITY_HEADING", "h->f32", p) -- radians
    local angle = math.deg(math.acos(math.clamp((-math.sin(cap) * dx + math.cos(cap) * dy) / math.max(plat, 0.01), -1, 1)))
    local devant = angle <= ANGLE
    if not devant and dist > PRES then
        return false, dist, false, 180
    end
    return vrai("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", p, ped, true, true), dist, devant, angle
end

local function demasquer(ped: string, p: string?, pourquoi: string, voisins: { string })
    local e = d
    if e == nil or e.grille then
        return
    end
    e.grille = true
    cesser_pose(ped)
    log("démasqué : " .. pourquoi)
    finir_role("démasqué")
    if p ~= nil then
        Jauge.alerter(p)
    end
    ranger()
    if e.trouvee ~= nil then
        Portee.grillees[cle_tenue(e.genre, e.souche)] = horloge + Portee.GRILLEE_S
    end
    if e.genre ~= "gang" and etoiles(ped) < 1 then -- une étoile tout de suite, sans l'avertissement du jeu
        appel("PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", ped, 1)
        log("démasqué : une étoile")
    end
    if e.genre == "police" then
        notifier("Your cover is blown. The police know this uniform now.")
        return
    end
    notifier("Your cover is blown. You will need other clothes.")
    if ATTAQUE[e.genre] then
        -- Celui qui vous a reconnu, et ceux des siens qui vous voient aussi. Le combat est la tâche du jeu.
        local n = 0
        for _, v in voisins do
            if n < 4 and existe(v) and collegue(e, info(v)) and not a_terre(v) and (v == p or (voit(v, ped, 15))) then
                n += 1
                Jauge.alerter(v)
                appel("TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", v, ped, 0, 0, 0, 0)
            end
        end
        log(n .. " personne(s) vous attaquent")
    end
end

-- Le regard interrogateur du jeu, par-dessus ce que la personne fait.
-- Le dernier avertissement dépend du métier : un policier vous interpelle, un homme de bande vous fait signe de venir.
local GESTES: { [string]: { number } } = {
    regard = { REGARD_DICO, REGARD_CLIP },
    police = { vise.joaat("gameplay@gestures@common@gender@cops@standing"), vise.joaat("po_neut_callout_fronthigh_r_001") },
}
-- Dès que son soupçon monte un peu, il se tourne vers vous, et vous suit tant que ça monte. Tâche du jeu, qui rend la
-- personne à ce qu'elle faisait.
Portee.TOURNE, Portee.ENCORE_S = 0.2, 3.0
function Portee.se_tourner(p: string, ped: string, s: any, monte: boolean, angle: number, dt: number)
    s.tourne = math.max(0, (s.tourne or 0) - dt)
    if monte and s.n >= Portee.TOURNE and s.tourne <= 0 and angle > 20 then
        s.tourne = Portee.ENCORE_S
        appel("TASK::TASK_TURN_PED_TO_FACE_ENTITY", "h,h,i32,f32,f32,f32->", p, ped, 2500, 0.0, 0.0, 0.0)
    end
end
local function interroger(p: string, ped: string, nom: string)
    local g = GESTES[nom] or GESTES.regard
    appel("TASK::TASK_TURN_PED_TO_FACE_ENTITY", "h,h,i32,f32,f32,f32->", p, ped, 2500, 0.0, 0.0, 0.0)
    if vrai("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", g[1]) then
        local b = buffer.create(0x90)
        buffer.writeu32(b, 0x08, g[1])
        buffer.writeu32(b, 0x0C, g[2])
        buffer.writef32(b, 0x14, 1.0)
        buffer.writef32(b, 0x18, 1.0)
        buffer.writef32(b, 0x20, 0.25)
        buffer.writef32(b, 0x24, 0.25)
        buffer.writei32(b, 0x28, -1)
        buffer.writeu32(b, 0x38, 32) -- en deuxième place, par-dessus ce que la personne fait
        buffer.writeu32(b, 0x40, 1)
        buffer.writef32(b, 0x50, -1.0)
        appel("TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,buf->", p, b)
    else
        appel("STREAMING::REQUEST_ANIM_DICT", "u32->", g[1])
    end
end

-- Se fondre dans le décor : plus d'invite à nous, c'est « Nearby spot » du mod Animations. Ce mod amène le personnage et le
-- relève quand il bouge ; ici, on constate seulement qu'il est installé.
local FONDU_PRES = 1.2 -- m : en deçà, la pose ne trompe personne
local FONDU_BAISSE = 0.15 -- par seconde
local function suivre_pose(ped: string, dt: number, role: any)
    local nom: any = nil
    if d ~= nil and role ~= nil and vise.exports.has("animations.pose") then
        local ok, n = pcall(vise.exports.call, "animations.pose")
        nom = if ok then n else nil
    end
    if nom ~= "Nearby spot" then
        if fondu ~= nil then
            log(string.format("pose quittée après %.1f s (%s)", fondu.t, if fondu.installe then "installé" else "pas encore installé"))
            fondu = nil
        end
        return
    end
    local f = fondu
    if f == nil then
        f = { t = 0, installe = false }
        fondu = f
        log("se fond dans le décor")
    end
    f.t += dt
    local pose = vrai("PED::IS_PED_USING_ANY_SCENARIO", "h->b", ped)
    if pose ~= f.installe then
        f.installe = pose
        log(string.format(if pose then "installé dans le décor après %.1f s" else "le jeu a fini la pose, %.1f s", f.t))
    end
end

-- Le soupçon, quatre fois par seconde ------------------------------------------------------------------
-- une jauge, mais moins sévère qu'en simple passant. Elle suit la méfiance que LE JEU donne à chaque collègue (sa liste de
-- témoins : pleine en 1 s environ pour un passant, relevé du 30/12), dix fois plus lentement, plus ce qui trahit un faux collègue. Bien se
-- tenir la fait vite redescendre. L'ancien calcul, à la distance seule, reste au menu le temps de comparer.
local natif = true
local JEU = 0.10 -- soupçon par seconde quand la méfiance du jeu est pleine
local SEVERITE = 2.1 -- le joueur : « 50 % plus suspicieux » (30/12, 1,5), « toujours trop facile » (2/1/2027)
local PASSE = 0.55 -- vous ne faites que passer, en marchant
local ACTES = 0.6 -- part des actes suspects (course, accroupi, arme)
local BAISSE_JEU = 0.08
local vues_du_jeu: { [string]: number } = {}
local function mefiance_du_jeu(p: string, dist: number): number
    local v = math.clamp(nombre("PLAYER::_GET_SUSPICION_LEVEL_OF_PED", "h->f32", p), 0, 1)
    local n = math.floor(v * 4 + 0.5)
    if n ~= (vues_du_jeu[p] or 0) then
        vues_du_jeu[p] = if n > 0 then n else nil
        log(string.format("méfiance du jeu : %d %% à %.1f m", n * 25, dist))
    end
    return v
end
vise.exports.provide("infiltration.natif", function(): boolean
    natif = not natif
    table.clear(soupcons)
    table.clear(vues_du_jeu)
    Jauge.montrer("tenue", {})
    log(if natif then "méfiance : elle suit celle du jeu" else "méfiance : notre ancienne jauge")
    return true
end)
-- Boîte noire (30/12) : des policiers ont tiré sur le joueur en uniforme au commissariat de Hamlet, cause inconnue. Journal seulement.
-- LAW::_IS_TRESPASSING_IN_ANY_AREA "h,i32->b" : 1, 2, 4 = trois sortes de zones (lu dans le code du jeu).
local boite = ""
local function noter(ped: string, vitesse: number, trahi: string): boolean
    local zones = ""
    for _, m in { 1, 2, 4 } do
        if vrai("LAW::_IS_TRESPASSING_IN_ANY_AREA", "h,i32->b", ped, m) then
            zones ..= " " .. m
        end
    end
    local etat = "intrusion :" .. (if zones == "" then " non" else zones) .. ", vous :" .. (if trahi == "" then " rien de suspect" else trahi) .. string.format(", reconnu %d/%d", Portee.reconnu(ped))
    if etat ~= boite then
        boite = etat
        local x, y, z = position(ped)
        log(string.format("boîte noire : %s, %.1f m/s, en %.0f %.0f %.0f", etat, vitesse, x or 0, y or 0, z or 0))
    end
    return zones ~= ""
end
-- La bonne tenue au bon endroit : libundercover.so le dit au jeu, qui ne vous croit plus en zone interdite. À redire chaque seconde.
-- Les zones interdites sont celles du jeu, avec ses contours à lui : libundercover.so dit dans lesquelles vous êtes (« undercover.zones »).
-- Chaque zone est rattachée une fois pour toutes au lieu connu le plus proche, et la tenue admise dans ce lieu ouvre toute la zone, ni plus
-- ni moins. Avant qu'une zone soit connue, la tenue l'ouvre si vous êtes près d'un de ses lieux (sinon une seconde d'intrusion à la limite).
local sans_lieu: { [string]: boolean } = {}
local PORTEE_ZONE = 150
local tous_lieux: { Zone & { r: number } } = {}
for _, l in LIEUX do
    local n = { nom = l[1], x = l[2], y = l[3], r = l[4], tenues = {} :: { [string]: boolean } }
    for _, t in string.split(l[5], " ") do
        if t ~= "gang" or INFILTRABLES[l[6]] then
            n.tenues[cle_tenue(t, l[6])] = true
        end
    end
    table.insert(tous_lieux, n)
end
do -- déjà rattachées
    local r: any = vise.storage.get("zones")
    if type(r) == "table" then
        for id, xy in r do
            for _, l in tous_lieux do
                if type(xy) == "string" and xy == string.format("%.0f %.0f", l.x, l.y) then
                    zone_de[id] = l
                end
            end
        end
    end
end
local function rattacher(id: string, x: number, y: number)
    local mieux, choisi = PORTEE_ZONE, nil
    for _, l in tous_lieux do
        local ecart = math.max(0, math.sqrt((x - l.x) ^ 2 + (y - l.y) ^ 2) - l.r)
        if ecart < mieux then
            mieux, choisi = ecart, l
        end
    end
    if choisi == nil then
        if not sans_lieu[id] then
            sans_lieu[id] = true
            log(string.format("zone du jeu %s : aucun lieu connu près de %.0f %.0f, elle reste interdite", id, x, y))
        end
        return
    end
    zone_de[id] = choisi
    log(string.format("zone du jeu %s : %s (à %.0f m de son cercle)", id, choisi.nom, mieux))
    local r: { [string]: string } = {}
    for i, l in zone_de do
        r[i] = string.format("%.0f %.0f", l.x, l.y)
    end
    pcall(vise.storage.set, "zones", r)
end
vise.events.on("undercover.zones", function(m: any)
    zones_ici = {}
    if type(m) == "table" and type(m.ids) == "string" then
        for id in string.gmatch(m.ids, "%x+") do
            table.insert(zones_ici, id)
        end
    end
end)
-- La bonne tenue au bon endroit : libundercover.so le dit au jeu, qui ne vous croit plus en zone interdite. À redire chaque seconde.
local acces = { n = 0, t = 0.0, etat = "0", ici = "" }
local MARGE = 75
local function a_portee(e: Deguisement, x: number, y: number): boolean
    for _, l in tous_lieux do
        local r = l.r + MARGE
        if l.tenues[cle_tenue(e.genre, e.souche)] and (x - l.x) ^ 2 + (y - l.y) ^ 2 < r * r then
            return true
        end
    end
    return false
end
local function dire_acces(ped: string, dt: number)
    local e = d
    local etat, ici = "0", ""
    local x, y = position(ped)
    if e ~= nil and role ~= nil and not e.grille and x ~= nil then
        local ouvertes, fermees = {}, {}
        for _, id in zones_ici do
            if zone_de[id] == nil then
                rattacher(id, x, y)
            end
            local z = zone_de[id]
            ici ..= string.format(" %s (%s)", id, if z == nil then "lieu inconnu" elseif z.tenues[cle_tenue(e.genre, e.souche)] then "ouverte" else "fermée")
            if z == nil then
                table.insert(fermees, "-" .. id)
            end
        end
        for id, z in zone_de do
            table.insert(if z.tenues[cle_tenue(e.genre, e.souche)] then ouvertes else fermees, (if z.tenues[cle_tenue(e.genre, e.souche)] then "" else "-") .. id)
        end
        table.sort(ouvertes)
        table.sort(fermees)
        table.move(fermees, 1, #fermees, #ouvertes + 1, ouvertes)
        etat = (if a_portee(e, x, y) then "1;" else "2;") .. table.concat(ouvertes, ",")
    end
    if ici ~= acces.ici then
        acces.ici = ici
        log("zones du jeu ici :" .. (if ici == "" then " aucune" else ici))
    end
    acces.t += dt
    if etat ~= acces.etat or (etat ~= "0" and acces.t >= 1) then
        acces.n = (acces.n + 1) % 100000
        acces.t, acces.etat = 0, etat
        pcall(vise.storage.set, "acces", acces.n .. ";" .. etat)
    end
end
-- Courant coupé par WAiNK IT 2.0 : la nuit, ou à l'intérieur, on vous reconnaît bien moins vite ; de tout près, à peine moins.
Portee.NOIR = { loin = 0.35, pres = 0.7, pres_m = 2.5 }
function Portee.part_vue(): number
    local ok, n = pcall(vise.exports.call, "waink.vue")
    return if ok and type(n) == "number" and n > 0 and n < 1 then n else 1
end
function Portee.dans_le_noir(ped: string): boolean
    local x, y, z = position(ped)
    local ok, oui = pcall(vise.exports.call, "waink.noir", x, y, z)
    local noir = ok and oui == true
    if noir and nombre("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped) == 0 then
        local h = nombre("CLOCK::GET_CLOCK_HOURS", "->i32")
        noir = h >= 20 or h < 6
    end
    if noir ~= (Portee.noir == true) then
        Portee.noir = noir
        log(if noir then "courant coupé autour de vous : reconnaissance réduite" else "plus dans le noir : reconnaissance normale")
    end
    return noir
end
local function surveiller(ped: string, voisins: { string }, dt: number)
    local e = d
    if e == nil or role == nil then
        return
    end
    alerte = math.max(0, alerte - dt)
    message_t = math.max(0, message_t - dt)
    local vitesse = nombre("ENTITY::GET_ENTITY_SPEED", "h->f32", ped)
    local a_pied = not en_vehicule(ped)
    local court = a_pied and vitesse > 3.6
    local bas = a_pied and nombre("PED::_GET_PED_MODE", "h->i32", ped) > 0
    local okm, main = appel("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
    local arme = okm and type(main) == "string" and main ~= AUCUN
    local vise_arme = vrai("PLAYER::IS_PLAYER_FREE_AIMING", "i32->b", nombre("PLAYER::GET_PLAYER_INDEX", "->i32"))
    local frappe = vrai("PED::IS_PED_SHOOTING", "h->b", ped) or vrai("PED::IS_PED_IN_MELEE_COMBAT", "h->b", ped)
    local acte = (if court then COURSE else 0) + (if bas then ACCROUPI else 0) + (if arme then ARME else 0) + (if vise_arme then VISE_ARME else 0)

    local trahi = (if court then " course" else "") .. (if bas then " accroupi" else "") .. (if arme then " arme en main" else "") .. (if vise_arme then " vise" else "")
    local intrus = noter(ped, vitesse, trahi)
    local noir = Portee.dans_le_noir(ped)
    local vus: { [string]: boolean } = {}
    for _, p in voisins do
        if not existe(p) then
            continue
        end
        local i = info(p)
        if not collegue(e, i) or en_vehicule(p) or a_terre(p) then
            continue
        end
        if CORPORATION[e.genre] then
            respecter(ped, p, i.groupe)
        end
        if not vrai("PED::IS_PED_IN_COMBAT", "h,h->b", p, ped) then
            Portee.tenir_relation(ped, p, i.groupe)
        end
        ouvrir(ped, i.faction)
        if natif then
            assourdir(p)
        end
        if vrai("PED::IS_PED_IN_COMBAT", "h,h->b", p, ped) then
            local _, a = appel("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "h,h->i32", p, ped)
            log(string.format("boîte noire : attaqué par %s, groupe %08X, faction %08X, relation %s, jeu %.2f, notre soupçon %.2f, %.1f m/s, %s", i.modele, i.groupe, i.faction,
                tostring(a), nombre("PLAYER::_GET_SUSPICION_LEVEL_OF_PED", "h->f32", p), if soupcons[p] ~= nil then soupcons[p].n else 0, vitesse, boite))
            demasquer(ped, p, "un collègue vous attaque", voisins)
            return
        end
        local s = soupcons[p] or { n = 0, regarde = false, prevenu = false }
        soupcons[p] = s
        vus[p] = true
        local oui, dist, devant, angle = voit(p, ped, if frappe then 30 else VUE_ACTE)
        s.vu_s = if oui and devant then math.min((s.vu_s or 0) + dt, 2) else math.max(0, (s.vu_s or 0) - dt * 0.5)
        if oui and dist <= LOIN then
            s.duree, s.pres = (s.duree or 0) + dt, math.min(s.pres or dist, dist)
        end
        s.max = math.max(s.max or 0, s.n)
        local hausse = 0
        local jeu = if natif then mefiance_du_jeu(p, dist) else 0

        if natif and oui and devant and not frappe then
            hausse = regard_de_face(dist, angle)
            if a_pied and vitesse > 0.6 and vitesse < 2.4 and acte == 0 then
                hausse *= PASSE
            end
            hausse = (hausse + jeu * JEU + acte * ACTES) * SEVERITE
            if i.chef and dist <= CHEF_LOIN then
                hausse = math.max(hausse * CHEF, if dist <= LOIN then HAUSSE_LOIN else 0)
            end
            if alerte > 0 then
                hausse *= 2
            end
            if not a_pied then
                hausse *= 0.3
            end
            if fondu ~= nil and fondu.installe then
                hausse = if i.chef then hausse * 0.4 else -FONDU_BAISSE
            elseif fondu ~= nil and fondu.t < 10 then
                hausse *= 0.25 -- il va s'installer : il a l'air occupé (démasqué pendant ce temps le 30/12)
            end
            if acte == 0 and hausse > 0 and (s.vu_s or 0) < REGARD.reaction then
                hausse = 0 -- le temps de vous remarquer
            end
            if intrus then
                hausse = 0 -- en zone interdite, la jauge du jeu fait tout : pas de deuxième jauge par-dessus
            end
        elseif oui and not devant then
            hausse = if natif and (dist > REGARD.dos or intrus) then 0 else DOS
        elseif oui then
            if frappe then
                demasquer(ped, p, "violence sous les yeux d'un collègue", voisins)
                return
            end
            hausse = if dist <= PRES then HAUSSE_PRES elseif dist <= MOYEN then HAUSSE_MOYEN elseif dist <= LOIN then HAUSSE_LOIN else 0
            if i.chef then
                hausse = if dist <= LOIN then hausse * CHEF elseif dist <= CHEF_LOIN then HAUSSE_LOIN else 0
            end
            if a_pied and vitesse > 0.6 and vitesse < 2.4 and acte == 0 then
                hausse *= MARCHE
            end
            hausse += acte
            if alerte > 0 then
                hausse *= 2
            end
            if not a_pied then
                hausse *= 0.3
            end
            if fondu ~= nil and (fondu.installe or fondu.t < 10) and dist > FONDU_PRES and acte == 0 then
                hausse = if i.chef then hausse * 0.4 else -FONDU_BAISSE
            end
        end
        if noir and hausse > 0 then
            hausse *= if dist <= Portee.NOIR.pres_m then Portee.NOIR.pres else Portee.NOIR.loin
        end
        -- Un collègue découvre le corps que vous avez laissé.
        if alerte <= 0 and e.corps ~= nil and existe(e.corps) and (voit(p, e.corps, VUE_CORPS)) then
            alerte = ALERTE_S
            e.corps = nil
            notifier("They found the body. Everyone is on edge.")
        end
        s.garde = if hausse > 0 then REGARD.oubli else math.max(0, (s.garde or 0) - dt)
        s.n = if hausse ~= 0 then math.max(0, s.n + hausse * dt) elseif natif and s.garde > 0 then s.n else math.max(0, s.n - (if natif then BAISSE_JEU else BAISSE) * dt)
        if s.n >= 1 then
            demasquer(ped, p, string.format("reconnu à %.1f m%s, vous :%s", dist, if i.chef then " par un chef" else "", if trahi == "" then " rien de suspect" else trahi), voisins)
            return
        elseif s.n >= PREVIENT and not s.prevenu then
            s.prevenu = true
            if message_t <= 0 then
                message_t = 10
                notifier("They are about to recognize you. Walk away.")
            end
            interroger(p, ped, e.genre)
        elseif s.n >= REGARDE and not s.regarde then
            s.regarde = true
            interroger(p, ped, "regard")
            log(string.format("on vous dévisage à %.1f m (soupçon %.2f, celui du jeu %.2f), vous :%s", dist, s.n,
                nombre("PLAYER::_GET_SUSPICION_LEVEL_OF_PED", "h->f32", p), if trahi == "" then " rien de suspect" else trahi))
            if message_t <= 0 then
                message_t = 10
                notifier("Someone is looking at you. Keep your distance.")
            end
        elseif s.n < 0.15 then
            s.regarde, s.prevenu = false, false
        else
            Portee.se_tourner(p, ped, s, hausse > 0, angle, dt)
        end
    end
    local jauges: { [string]: number } = {}
    for p, s in soupcons do
        jauges[p] = s.n
    end
    Jauge.montrer("tenue", jauges)
    for p, s in soupcons do -- parti ou hors de vue
        if not vus[p] then
            s.n -= (if natif then BAISSE_JEU else BAISSE) * dt
            if s.n <= 0 then
                if (s.duree or 0) >= 2 then -- pour régler la sévérité
                    log(string.format("croisé : %.0f s en vue à moins de %.0f m, au plus près %.1f m, soupçon au plus haut %.2f", s.duree, LOIN, s.pres or 0, s.max or 0))
                end
                soupcons[p] = nil
            end
        end
    end
end

-- Même tenue, à votre taille ------------------------------------------------------------------------------
-- Quand le jeu refuse sur vous les habits d'une personne (du même sexe), on lit la tenue d'un personnage équivalent
-- (même métier), venu une seconde au-dessus de vous, invisible, puis retiré.
local troupe = NpcDirector.Director.new({ default_cleanup_mode = "release" })
local ENFANTS: { [string]: boolean } = {} -- jamais
for nom in string.gmatch(DOUBLES.enfants, "%S+") do
    ENFANTS[string.upper(vise.mm3_64(nom))] = true
end
local lues: { [string]: any } = {} -- tenues lues ; false : introuvable
local lues_de: { [string]: any } = {} -- le modèle qui les portait
local a_ma_taille: { [string]: boolean } = {} -- même sexe, mais le jeu a refusé ses propres habits sur vous
type Doublure = { nom: string?, cle: string, noms: { string }, p: string?, t: number, homme: boolean, ped: string }
local doublure: Doublure? = nil
local function renvoyer(q: Doublure)
    if q.p ~= nil then
        troupe:delete(q.p)
        q.p, invisible = nil, nil
    end
end
local function faire_doublure(q: Doublure)
    renvoyer(q)
    local nom = table.remove(q.noms, 1)
    local x, y, z = position(q.ped)
    if nom == nil or x == nil then
        lues[q.cle] = false
        doublure = nil
        log("aucune tenue équivalente pour " .. q.cle)
        return
    end
    q.t, q.nom = 0, nom
    troupe:spawn_async({ model = vise.mm3_64(nom), x = x, y = y, z = z + 7, heading = 0, search_radius = 3, timeout_ms = 6000,
        snap_ground = false, visible = false, invincible = true, block_non_temp_events = true, mission_entity = true, behavior = "none" }, function(p: string?, err: string?)
        if p ~= nil then
            appel("ENTITY::SET_ENTITY_VISIBLE", "h,b->", p, false)
            appel("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p, true)
        end
        if doublure ~= q then
            if p ~= nil then
                troupe:delete(p)
            end
        elseif p == nil then
            log("équivalent " .. nom .. " pas venu : " .. tostring(err))
            faire_doublure(q)
        else
            q.p, q.t, invisible = p, 0, p
        end
    end)
end
local function suivre_doublure(dt: number)
    local q = doublure
    if q == nil then
        return
    end
    q.t += dt
    local p = q.p
    if p == nil then
        if q.t > 9 then
            faire_doublure(q)
        end
        return
    end
    if q.t < 0.6 then
        return -- le jeu l'habille
    end
    local l = if existe(p) then Tenue.lire(p) else nil
    if l ~= nil then
        local h, assez = Tenue.habits(l, q.homme)
        if assez then
            lues[q.cle] = l
            lues_de[q.cle] = if q.nom ~= nil then vise.mm3_64(q.nom) else nil
            log(string.format("tenue équivalente lue pour %s : %d pièces", q.cle, #h))
            renvoyer(q)
            doublure = nil
            return
        end
    end
    if q.t > 4 or l == nil and not existe(p) then
        faire_doublure(q)
    end
end
local function cle_de(i: Info, homme: boolean): string
    return i.modele .. (if homme then " m" else " f")
end
-- Les pièces, nil tant qu'on les cherche, false si introuvables.
local function equivalent(ped: string, i: Info, homme: boolean): any
    local cle = cle_de(i, homme)
    if lues[cle] == nil and doublure == nil then
        local noms = {}
        for _, nom in LISTE[i.genre] or {} do -- modèle inconnu, ou refusé : quelqu'un du même métier
            if #noms < 2 and i.genre ~= "gang" and (string.find(nom, "_m_", 1, true) ~= nil) == homme then
                table.insert(noms, nom)
            end
        end
        table.insert(noms, if homme then DOUBLES.generique.m else DOUBLES.generique.f)
        local q: Doublure = { cle = cle, noms = noms, p = nil, t = 0, homme = homme, ped = ped }
        doublure = q
        faire_doublure(q)
    end
    return lues[cle]
end

-- Se changer ----------------------------------------------------------------------------------------
-- Un genou à terre, comme pour examiner le corps : scénario du jeu, arrêté par nous dès que les vêtements sont mis.
local ACCROUPIR = vise.joaat("kneel_inspect_ground")
local GESTE_S = 1.0 -- s à genoux avant le noir
local function jouer_geste(ped: string): boolean
    return (appel("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ped, ACCROUPIR, -1, true, 0, -1.0, false))
end

type Travail = { j: any, t: number, geste: boolean, cache: boolean, fin: (string) -> () }
local travail: Travail? = nil
local pause = 0.0

local function changer(ped: string, voulu: any, copie: number?, avec_geste: boolean, fin: (string) -> ())
    local suite = fin
    fin = function(r: string)
        if r == "ok" then
            log("tenue enregistrée du personnage : " .. Tenue.enregistrer(ped, qui()))
        end
        suite(r)
    end
    local j = Tenue.mettre(ped, voulu, copie, log)
    local g = avec_geste and jouer_geste(ped)
    j.attendre = avec_geste -- on ne change qu'une fois caché par la transition
    travail = { j = j, t = 0, geste = g, cache = false, fin = fin }
end

-- Vos habits, avec le chapeau et les lunettes que vous portez maintenant.
local function a_vous(ped: string, e: Deguisement): any
    local porte = Tenue.lire(ped)
    return if porte == nil then e.propres else Tenue.et(Tenue.sans_tete(e.propres), Tenue.tete(porte))
end
local function remettre(ped: string): boolean
    local e = d
    if e == nil or travail ~= nil then
        return false
    end
    local function second(r: string)
        if r == "ok" then
            quitter("vos habits")
        else
            notifier("Could not get your clothes back on. A wardrobe will do.")
        end
    end
    changer(ped, a_vous(ped, e), nil, true, function(r: string)
        if r == "ok" or e.copie == nil then
            second(r)
        else -- la copie gardée par le jeu, telle quelle ; après un redémarrage elle n'existe plus
            changer(ped, e.propres, e.copie, false, second)
        end
    end)
    return true
end

-- Le corps finit en sous-vêtements. Il n'est jamais nu : au moindre refus, on essaie l'ensemble suivant, sinon il reste habillé.
-- Écran au noir, le jeu retire les corps qu'il juge inutiles : celui-ci est réservé une minute, puis rendu au jeu.
local RESERVE_S = 60
local reserves: { [string]: number } = {}
local function reserver(p: string)
    if not vrai("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", p) then
        appel("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", p, true, true)
        reserves[p] = RESERVE_S
    end
end
-- Le corps dépouillé porte encore ses habits : il les prête, et ne les quitte qu'une fois les prêteurs venus.
local a_deshabiller: { p: string, lui: any, homme: boolean, t: number, q: any }? = nil
local function rendre_corps(dt: number, tous: boolean)
    for p, reste in reserves do
        reserves[p] = if a_deshabiller ~= nil and a_deshabiller.p == p then math.max(reste, 5) else reste - dt
        if tous or reserves[p] <= 0 then
            reserves[p] = nil
            if existe(p) then
                appel("ENTITY::SET_PED_AS_NO_LONGER_NEEDED", "buf->", buffer.fromstring(p))
            end
        end
    end
end
local rhabillage: { j: any, p: string, lui: any, homme: boolean, essai: number, copie: number?, retour: boolean }? = nil
local function deshabiller(p: string, lui: any, homme: boolean, essai: number, copie: number?)
    if not existe(p) then
        Tenue.rendre(copie)
        log("le corps n'est plus là")
        return
    end
    for n = essai, 4 do
        local voulu = Tenue.sous_vetements(lui, homme, n)
        if voulu ~= nil then
            rhabillage = { p = p, lui = lui, homme = homme, essai = n, copie = copie, retour = false, j = Tenue.mettre(p, voulu, nil, function(m: string)
                log("le corps : " .. m)
            end) }
            return
        end
    end
    Tenue.rendre(copie)
    log("le corps garde ses vêtements : aucun sous-vêtement accepté")
end
local function suivre_corps(dt: number)
    local q = rhabillage
    if q == nil then
        return
    end
    if not existe(q.p) then
        q.j.annuler()
        Tenue.rendre(q.copie)
        rhabillage = nil
        log("le corps n'est plus là")
        return
    end
    local r = q.j.avancer(dt)
    if r == nil then
        return
    end
    rhabillage = nil
    if q.retour or r == "ok" then
        Tenue.rendre(q.copie)
    elseif r == "rate" then -- tenue incomplète : il retrouve la sienne
        q.retour = true
        q.j = Tenue.mettre(q.p, q.lui, q.copie, function(m: string)
            log("le corps, retour : " .. m)
        end)
        rhabillage = q
    else
        deshabiller(q.p, q.lui, q.homme, q.essai + 1, q.copie)
    end
end

-- La tenue 0 : vos habits d'avant le premier déguisement. On y revient toujours, de la tenue 1, 2 ou 3, même si le
-- déguisement s'est arrêté tout seul entre-temps. Elle ne change que si vous vous habillez autrement (garde-robe, boutique).
local function cle_base(): string
    return string.format("tenue0_%08X", qui())
end
local function tenue_zero(moi: any, homme: boolean): (any, boolean)
    local r: any = vise.storage.get(cle_base())
    if type(r) ~= "table" then
        return moi, false
    end
    local propres, dernier = Tenue.relire(r.propres), Tenue.relire(r.habits)
    if propres == nil then
        return moi, false
    end
    -- Encore dans le dernier déguisement, ou dans la tenue 0 à laquelle il manque des pièces : la tenue 0 reste la même.
    if dernier ~= nil and Tenue.part_base(dernier, moi) >= 0.6 or Tenue.partie_de(moi, propres) then
        return propres, true
    end
    if dernier ~= nil then -- d'autres habits : sans ce qui resterait de l'uniforme d'avant
        return Tenue.sans_restes(moi, dernier, propres, homme) or moi, false
    end
    return moi, false
end
local perso_vu, depuis_perso = 0, 0.0 -- personnage joué, et depuis combien de temps
local malheur = 99.0 -- secondes depuis la dernière mort ou arrestation
-- Plus aucune remise automatique d'habits, même après une mort ou une arrestation : une tenue prise est une tenue normale.
-- Vos habits d'avant reviennent seulement par le sac ou le menu.
local function prendre(ped: string, p: string)
    local oke, essai_en_cours = pcall(vise.exports.call, "essai_tenue.actif")
    if oke and essai_en_cours == true then
        log("essai d'uniforme en cours : revenez d'abord à vos habits (menu Tests)")
        pause = 5
        return
    end
    local homme = vrai("PED::IS_PED_MALE", "h->b", ped)
    local moi, lui = Tenue.lire(ped), Tenue.lire(p)
    if moi == nil or lui == nil then
        log("vêtements illisibles, rien de changé")
        return
    end
    local autre = a_ma_taille[p] == true
    local source: any = if autre then lues[cle_de(info(p), homme)] else lui
    if type(source) ~= "table" then
        return
    end
    local habits, assez = Tenue.habits(source, homme)
    habits = Tenue.sans_tete(habits)
    local voulu = Tenue.composer(moi, Tenue.et(habits, Tenue.tete(moi)))
    if not assez or voulu == nil then
        log("pas de quoi s'habiller, rien de changé")
        return
    end
    local i = info(p)
    if d ~= nil and d.qui ~= qui() then -- celui de l'autre personnage : ses habits ne sont pas les vôtres (29/12)
        finir_role("autre personnage")
        ailleurs[d.qui] = d
        d = nil
    end
    if d ~= nil and d.trouvee ~= nil then
        quitter("une autre tenue")
    end
    local ancien = d
    local x, y, z = position(ped)
    -- Le sac avec vos habits : juste derrière vous, du côté opposé au corps.
    local cx, cy = position(p)
    local vx, vy = (x or 0) - (cx or 0), y - cy
    local n = math.max(0.01, math.sqrt(vx * vx + vy * vy))
    local sx, sy = (x or 0) + vx / n * 0.6, y + vy / n * 0.6
    local copie: number? = nil
    if ancien == nil then
        copie = Tenue.copier(ped)
    end
    log(string.format("on prend %d pièces à %s (%s / %s, groupe %08X, faction %08X)", #habits, i.modele, i.genre, i.souche, i.groupe, i.faction))
    pris[p] = true
    reserver(p)
    local tenue_de: any = if autre then lues_de[cle_de(info(p), homme)] else modele_de(p)
    local preteur = Preteur.demander(tenue_de, habits, log)
    pcall(vise.exports.call, "affaires.touche", p) -- Loose Ends : vos empreintes
    changer(ped, voulu, nil, true, function(r: string)
        if r ~= "ok" then
            pris[p] = nil
            Preteur.finir(preteur)
            if r == "rate" then -- tenue incomplète : on remet ce qu'il portait
                changer(ped, moi, if ancien == nil then copie else nil, false, function(r2: string)
                    log("retour à la tenue d'avant : " .. r2)
                    if ancien == nil then
                        Tenue.rendre(copie)
                    end
                end)
            elseif ancien == nil then
                Tenue.rendre(copie)
            end
            if autre then
                refus[p] = "pose"
            else
                a_ma_taille[p] = true -- on essaiera la même tenue, prise sur quelqu'un d'autre
            end
            notifier("These clothes do not fit.")
            return
        end
        finir_role("nouvelle tenue")
        local propres, gardee = moi, false
        if ancien ~= nil then
            propres = ancien.propres
        else
            -- Sans les gants que Loose Ends vous a mis avec le bandeau : ils ne sont pas à vous.
            local okg, gant = pcall(vise.exports.call, "gants.piece")
            local a_vous = {}
            for _, q in moi do
                if not (okg and gant ~= nil and q.kit == gant) then
                    table.insert(a_vous, q)
                end
            end
            propres, gardee = tenue_zero(a_vous, homme)
            if propres ~= a_vous then
                Tenue.rendre(copie) -- elle montre ce que vous portiez là, pas la tenue 0
                copie = nil
            end
            log(if gardee then "tenue 0 : la même qu'avant" else "tenue 0 : vos habits du moment, enregistrés")
        end
        vise.storage.set(cle_base(), { propres = Tenue.ecrire(propres), habits = Tenue.ecrire(habits), net = true })
        if ancien ~= nil then
            Preteur.finir(ancien.preteur)
        end
        d = { preteur = preteur, tenue_de = tenue_de, genre = i.genre, souche = i.souche, groupe = i.groupe, faction = i.faction, habits = habits,
            propres = propres, copie = if ancien then ancien.copie else copie, qui = qui(), grille = false,
            x = if ancien then ancien.x else sx, y = if ancien then ancien.y else sy, z = if ancien then ancien.z else z,
            corps = p, age = 0 }
        alerte = 0
        ranger()
        a_deshabiller = { p = p, lui = lui, homme = homme, t = 0, q = preteur }
        -- Un collègue a tout vu : la tenue est grillée d'avance.
        local autres = autour(ped)
        for _, v in autres do
            if v ~= p and existe(v) and collegue(d :: any, info(v)) and not a_terre(v) and (voit(v, ped, VU_CHANGER)) then
                demasquer(ped, v, "vu en train de vous changer", autres)
                return
            end
        end
        local t = TEXTES[i.genre] or TEXTES.civil
        notifier(t[1] .. ". " .. t[2] .. (if i.genre == "civil" or i.genre == "prisoner" then "" else " Do not get too close."))
    end)
end

-- Invites --------------------------------------------------------------------------------------------
-- L'invite « maintenir » du jeu, trouvée dans sa table de définitions (même méthode que Pickpocket). Lecture seule.
local TABLE_DEFINITIONS, TAILLE, MAINTIEN = 0x14A9B3EB8, 0x150, 3
-- Croix / A, appui simple : le second bouton d'interaction du jeu, mêmes réglages que l'invite habituelle (Triangle / Y).
-- Une définition sans distances (-1) est acceptée par le jeu mais ne s'affiche jamais : on les vérifie.
local AUTRE_BOUTON, BOUTON_A = 0xC0B37A4C, 0x4DADD5C3
local SAUT = vise.joaat("INPUT_JUMP")
local autre_bouton = false
local definitions: { number } = {}
Portee.MAINTENIR_S = 0.6
Portee.bouton_corps = 0x7B247722 -- Carré, relu dans la table du jeu juste après
-- « TAKE CLOTHES » à maintenir : une variante du jeu, ajoutée à l'invite du corps, change son type en « maintien » et lui
-- donne la durée MEDIUM_TIMED_EVENT (0,6 s). Tout le reste (touche, affichage avec PICK UP et LOOT) ne bouge pas.
Portee.maintiens = { 0xC5671AE9 }
do
    local function lire(a: number, n: number): buffer?
        local ok, b = pcall(vise.memory.read, a, n)
        return if ok and type(b) == "buffer" and buffer.len(b) >= n then b else nil
    end
    local tete = lire(TABLE_DEFINITIONS, 16)
    local debut = if tete then buffer.readu32(tete, 0) + buffer.readu32(tete, 4) * 4294967296 else 0
    local toutes: { buffer } = {}
    local modele: buffer? = nil
    if tete ~= nil and debut > 0x10000 and debut < 0x7FFFFFFFF000 then
        for i = 0, buffer.readu16(tete, 8) - 1 do
            local x = lire(debut + i * TAILLE, TAILLE)
            if x ~= nil then
                table.insert(toutes, x)
                if buffer.readu32(x, 0) == Prompt.DEFINITION then
                    modele = x
                end
            end
        end
    end
    if modele ~= nil then
        local m = modele
        local c: { { number } } = {}
        for _, x in toutes do
            if buffer.readu32(x, 0) == AUTRE_BOUTON and buffer.readu32(x, 8) == BOUTON_A and buffer.readf32(x, 0x24) > 0 and buffer.readf32(x, 0x2C) > 0 then
                autre_bouton = true
            elseif buffer.readu32(x, 0x20) == MAINTIEN and buffer.readu32(x, 8) == buffer.readu32(m, 8) then
                local ecart = 0
                for o = 12, TAILLE - 4, 4 do
                    ecart += if buffer.readu32(x, o) ~= buffer.readu32(m, o) then 1 else 0
                end
                table.insert(c, { ecart, buffer.readu32(x, 0) })
            end
        end
        table.sort(c, function(a, b)
            return if a[1] ~= b[1] then a[1] < b[1] else a[2] < b[2]
        end)
        -- Vos habits au sac, à maintenir aussi : sur Croix s'il y a un modèle, sinon sur Triangle ; le simple appui en dernier.
        for _, x in toutes do
            if #definitions < 3 and buffer.readu32(x, 0x20) == MAINTIEN and buffer.readu32(x, 8) == BOUTON_A and buffer.readf32(x, 0x24) > 0 and buffer.readf32(x, 0x2C) > 0 then
                table.insert(definitions, buffer.readu32(x, 0))
            end
        end
        for i = 1, math.min(6, #c) do
            table.insert(definitions, c[i][2])
        end
        if autre_bouton then
            table.insert(definitions, AUTRE_BOUTON)
        end
    end
    for _, x in toutes do
        if buffer.readu32(x, 0) == MODELE_CORPS then
            Portee.bouton_corps = buffer.readu32(x, 8)
        end
    end
end
local invite: { id: number, sur: string, liste: boolean?, libre: boolean?, carre: boolean?, appui: boolean? }? = nil -- libre : bouton vu relâché depuis
local invite_t, invite_dite = 0.0, false
local function retirer()
    Portee.tenu = nil
    if invite ~= nil then
        if invite.liste then
            Liste.retirer(invite.id)
        elseif invite.carre then -- créée ici, prompt_helpers ne la connaît pas
            if Prompt.exists(invite.id) then
                appel("PLAYER::_UNREGISTER_STANDALONE_INTERACTION", "i32->", invite.id)
            end
        else
            Prompt.remove(invite.id)
        end
        invite = nil
    end
end
local function montrer(sur: string, creer: () -> (number?, string?))
    if invite ~= nil then
        if invite.sur == sur then
            return
        end
        retirer()
    end
    local appui = Prompt.DEFINITION
    local id: number? = nil
    for _, def in definitions do
        Prompt.DEFINITION = def
        id = creer()
        Prompt.DEFINITION = appui
        if id ~= nil then
            if #definitions > 1 then
                log(string.format("invite : définition 0x%08X acceptée%s", def, if def == AUTRE_BOUTON then " (Croix / A)" else " (bouton habituel)"))
            end
            definitions = { def }
            break
        end
    end
    id = id or creer() -- pas d'invite à maintenir : un simple appui
    if id ~= nil then
        invite = { id = id, sur = sur }
        invite_t = 0
    end
end

-- « TAKE CLOTHES » est fixée aux jambes du corps : loin du torse, où sont PICK UP et LOOT,
-- le jeu affiche les trois ensemble. Rien à déplacer : l'invite suit le corps toute seule.
local corps_refuse = false -- le jeu n'a pas voulu de l'invite au corps : liste
local creer_au_corps: (corps: string) -> number?
function creer_au_corps(corps: string): number?
    local os: number? = nil
    for _, nom in JAMBES do
        local ok, n = appel("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", corps, nom)
        if ok and type(n) == "number" and n >= 0 then
            os = n
            break
        end
    end
    if os == nil then
        return nil
    end
    local ok, id = appel("PLAYER::_REGISTER_STANDALONE_INTERACTION", "i32,v3,h,v3,b,b,i32,b->i32",
        MODELE_CORPS, 0, 0, 0, corps, 0, 0, 0, false, false, os, false)
    if not ok or type(id) ~= "number" or id == 0 then
        return nil
    end
    Prompt.set_text(id, Liste.texte("Take clothes"))
    for _, v in VARIANTES_CORPS do
        appel("PLAYER::_ADD_INTERACTION_OPTION_FLAG", "i32,u32->", id, v)
    end
    if Portee.maintiens[1] ~= nil then
        appel("PLAYER::_ADD_INTERACTION_OPTION_FLAG", "i32,u32->", id, Portee.maintiens[1])
    end
    if not appel("PLAYER::_GRANT_INTERACTION", "i32->", id) then
        appel("PLAYER::_UNREGISTER_STANDALONE_INTERACTION", "i32->", id)
        return nil
    end
    return id
end

-- Le corps le plus proche dont on peut prendre les habits.
local function chercher_corps(ped: string, voisins: { string }): string?
    local jx, jy, jz = position(ped)
    if jx == nil then
        return nil
    end
    local mieux: string?, dmin = nil, PORTEE
    for _, p in voisins do
        if pris[p] or refus[p] ~= nil or not existe(p) then
            continue
        end
        local x, y, z = position(p)
        local dist = if x ~= nil then math.sqrt((x - jx) ^ 2 + (y - jy) ^ 2) else 99
        if dist < dmin and math.abs(z - jz) < 1.6 and vrai("PED::IS_PED_HUMAN", "h->b", p) and not en_vehicule(p) and hors_combat(p) then
            if ENFANTS[info(p).modele] then
                refus[p] = "enfant"
                continue
            end
            local homme = vrai("PED::IS_PED_MALE", "h->b", ped)
            if vrai("PED::IS_PED_MALE", "h->b", p) ~= homme then
                refus[p] = "sexe" -- voulu : on ne prend que les habits de son sexe
                continue
            end
            local l = Tenue.lire(p)
            local habits, assez = nil, false
            if l ~= nil then
                habits, assez = Tenue.habits(l, homme)
            end
            if not assez then
                refus[p] = "habits"
                log(string.format("corps %s : rien à mettre (%d pièces, %d vêtements)", info(p).modele, if l then #l else 0, if habits then #habits else 0))
                continue
            end
            if a_ma_taille[p] then
                local e = equivalent(ped, info(p), homme)
                if e == nil then
                    continue -- en cours : l'invite vient dès qu'elle est lue
                elseif e == false then
                    refus[p] = "taille"
                    continue
                end
            end
            mieux, dmin = p, dist
        end
    end
    return mieux
end

-- Entre deux passages, un seul corps est suivi à chaque image : dès qu'il est à portée, on n'attend pas le passage suivant et
-- « TAKE CLOTHES » arrive en même temps que PICK UP et LOOT (28/12).
local guet = { corps = nil :: string?, vu = false }
local function guetter(ped: string, voisins: { string })
    local x, y = position(ped)
    local mieux: string?, dmin = nil, 1e9
    for _, p in voisins do
        if x ~= nil and not pris[p] and refus[p] == nil and existe(p) then
            local px, py = position(p)
            local dist = if px ~= nil then math.sqrt((px - x) ^ 2 + (py - y) ^ 2) else 99
            if dist < 8 then
                dist += if hors_combat(p) then 0 else 100 -- debout : seulement si personne n'est à terre
                if dist < dmin then
                    mieux, dmin = p, dist
                end
            end
        end
    end
    if guet.corps ~= mieux then
        guet.corps, guet.vu = mieux, false
    end
end
local function guet_arrive(ped: string): boolean
    local p = guet.corps
    if p == nil or not existe(p) then
        return false
    end
    local x, y, z = position(ped)
    local px, py, pz = position(p)
    local la = x ~= nil and px ~= nil and (px - x) ^ 2 + (py - y) ^ 2 < PORTEE ^ 2 and math.abs(pz - z) < 1.6 and hors_combat(p)
    local arrive = la and not guet.vu
    guet.vu = la
    return arrive
end

-- Reprise après un rechargement du script ou de la partie --------------------------------------------------
local reprise: any = vise.storage.get("deguisement")
local reprise_t, reprise_vu = 0.0, 0
local function reprendre(ped: string, dt: number)
    local r = reprise
    reprise_t += dt
    if reprise_t < 3 then
        return
    end
    reprise_t = 0
    local habits, propres = Tenue.relire(r.habits), Tenue.relire(r.propres)
    if habits == nil or propres == nil or d ~= nil then
        reprise = nil
        return
    end
    if qui() ~= tonumber(r.qui, 16) then
        return -- l'autre personnage : on attend son retour
    end
    if Tenue.part_base(habits, Tenue.lire(ped)) >= 0.6 then
        d = { preteur = Preteur.demander(r.tenue_de, habits, log), tenue_de = r.tenue_de, genre = if r.genre == "gang" and not INFILTRABLES[r.souche] then "civil" else r.genre, souche = if r.genre == "gang" and not INFILTRABLES[r.souche] then "civil" else r.souche, groupe = tonumber(r.groupe, 16) or 0, faction = tonumber(r.faction, 16) or 0,
            habits = habits, propres = propres, copie = nil, qui = qui(), grille = r.grille == true, x = r.x, y = r.y, z = r.z, corps = nil, age = 99 }
        reprise = nil
        log("déguisement repris : " .. d.genre .. (if d.grille then " (grillé)" else ""))
        return
    end
    reprise_vu += 1
    if reprise_vu >= 4 then -- le jeu habille par étapes au chargement : on laisse 12 s
        reprise = nil
        ranger()
        log("plus dans la tenue enregistrée : oubliée")
        -- Partie enregistrée en uniforme : si le jeu n'a pas su le rendre, vous seriez à moitié habillé.
        local porte = Tenue.lire(ped)
        if porte ~= nil and travail == nil and not en_mission() and not select(2, Tenue.habits(porte, vrai("PED::IS_PED_MALE", "h->b", ped))) then
            changer(ped, Tenue.et(Tenue.sans_tete(propres), Tenue.tete(porte)), nil, false, function(res: string)
                log("à moitié habillé au chargement, vos habits : " .. res)
            end)
        end
    end
end

-- Une autre sauvegarde est chargée, sans relancer le jeu : ce que vous portiez avant ne compte plus. Si cette sauvegarde vous a en uniforme, il est
-- repris ; sinon il est oublié, et vos habits restent les vôtres (2/1/2027 : l'uniforme d'avant était remis par-dessus). Vrai si elle vient de changer.
function Portee.autre_partie(): boolean
    local ok, n = pcall((vise :: any).gameui.save_get, "undercover")
    if not ok or type(n) ~= "number" or n == Portee.partie then
        return false
    end
    local premiere = Portee.partie == nil
    Portee.partie = n
    if premiere then
        return false
    end
    for _, e in ailleurs do
        Tenue.rendre(e.copie)
        Preteur.finir(e.preteur)
    end
    table.clear(ailleurs)
    table.clear(pris)
    finir_role("autre sauvegarde")
    if d ~= nil then
        ranger()
        Tenue.rendre(d.copie)
        Preteur.finir(d.preteur)
        d = nil
    end
    reprise, reprise_t, reprise_vu = vise.storage.get("deguisement"), 0, 0
    log("autre sauvegarde chargée : " .. (if reprise ~= nil then "uniforme à vérifier" else "pas de déguisement"))
    return true
end

-- Essais (menu de VISE) --------------------------------------------------------------------------------
-- ko : secondes avant de tomber ; jauge : valeur montrée par l'essai de la jauge.
type Essai = { p: string, t: number, ko: number?, jauge: number? }
local essais: { Essai } = {}
local essai_anim: number? = nil
local demande_habits = false
local function faire_venir(genre: string, cote: number?, loin: number?, suite: ((Essai) -> ())?): boolean
    local ped = joueur()
    if ped == nil or #essais >= 4 then
        return false
    end
    local avant = if vrai("PED::IS_PED_MALE", "h->b", ped) then "_m_" else "_f_"
    local choix: { string } = {}
    for _, nom in LISTE[genre] or {} do
        if string.sub(nom, 2, 4) == avant then
            table.insert(choix, nom)
        end
    end
    local x, y, z = position(ped)
    local ok, _, _, rz = appel("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
    if #choix == 0 or x == nil or not ok or type(rz) ~= "number" then
        return false
    end
    if math.abs(rz) > 6.4 then
        rz = math.rad(rz)
    end
    local nom = choix[math.random(1, #choix)]
    local c, l = cote or 0, loin or 3
    troupe:spawn_async({ model = vise.mm3_64(nom), x = x - math.sin(rz) * l + math.cos(rz) * c, y = y + math.cos(rz) * l + math.sin(rz) * c, z = z, heading = rz + math.pi,
        snap_ground = true, mission_entity = true, behavior = "none" }, function(p: string?, err: string?)
        if p == nil then
            log("essai : " .. nom .. " pas apparu (" .. tostring(err) .. ")")
            return
        end
        local q: Essai = { p = p, t = 180 }
        table.insert(essais, q)
        if suite ~= nil then
            suite(q)
            log("essai : " .. nom .. " debout")
        else
            appel("TASK::TASK_KNOCKED_OUT", "h,i32,b->", p, 600000, false)
            log("essai : " .. nom .. " à terre")
        end
    end)
    return true
end
for _, g in { "police", "security" } do
    vise.exports.provide("infiltration.essai_" .. g, function(): boolean
        return faire_venir(g)
    end)
end
-- Debout cinq secondes, puis à terre : le temps de voir son chapeau et ses lunettes.
vise.exports.provide("infiltration.essai_chapeau", function(): boolean
    return faire_venir("security", 0, 4, function(q)
        q.ko = 5
    end)
end)
-- La jauge seule : un policier (bleue) et un garde (ambre), de 0 à pleine en dix secondes, puis la marque d'alerte.
vise.exports.provide("infiltration.essai_jauge", function(): boolean
    if not Jauge.active() or #essais > 2 then
        return false
    end
    local function montrer_jauge(q: Essai)
        q.jauge, q.t = 0.1, 30
    end
    Jauge.chercher()
    -- Le policier devant vous : la flèche au-dessus de sa tête. Le garde derrière à droite : l'arc.
    local a = faire_venir("police", -2, 7, montrer_jauge)
    local b = faire_venir("security", 5, -5, montrer_jauge)
    return a and b
end)
-- Un collègue de votre tenue, debout à 8 m, face à vous : la vraie méfiance.
vise.exports.provide("infiltration.essai_collegue", function(): boolean
    local e = d
    return e ~= nil and faire_venir(e.genre, 0, 8, function() end)
end)
-- L'animation qui faisait ressortir vos habits, huit secondes.
vise.exports.provide("infiltration.essai_animation", function(): boolean
    local ped = joueur()
    if ped == nil or d == nil or travail ~= nil or essai_anim ~= nil then
        return false
    end
    local ok = appel("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ped, 0x281E9F1E, -1, true, 0, -1.0, false)
    essai_anim = if ok then 8 else nil
    return ok
end)
-- Au journal seulement : où en est le déguisement.
vise.exports.provide("infiltration.essai_etat", function(): boolean
    local ped, e = joueur(), d
    if ped == nil then
        return false
    end
    local porte = Tenue.lire(ped)
    if e == nil then
        log(string.format("état : pas de déguisement ; %d pièces portées", if porte ~= nil then #porte else 0))
    else
        log(string.format("état : %s / %s, rôle %s, grillé %s ; tenue portée à %.0f %% ; tenue 0 : %d pièces, portée à %.0f %% ; jauge %s", e.genre, e.souche,
            if role ~= nil then "actif" else "inactif", tostring(e.grille), Tenue.part_base(e.habits, porte) * 100, #e.propres,
            Tenue.part_base(e.propres, porte) * 100, if Jauge.active() then "prête" else "absente"))
    end
    return true
end)
vise.exports.provide("infiltration.habits", function(): boolean
    demande_habits = d ~= nil and d.trouvee == nil
    return demande_habits
end)
-- Pour nos autres mods : le métier que vous semblez avoir, ou nil (pas de déguisement, ou grillé).
vise.exports.provide("infiltration.role", function(): string?
    return if d ~= nil and role ~= nil then d.genre else nil
end)

-- Le métier d'une personne (police, garde…), pour que WAiNK IT 2.0 envoie d'abord quelqu'un du lieu.
vise.exports.provide("infiltration.metier", function(ped: string): string?
    local ok, i = pcall(info, ped)
    return if ok and i ~= nil then i.genre else nil
end)

-- Portez-vous un déguisement, même grillé ? (gants de Loose Ends)
vise.exports.provide("infiltration.deguise", function(): boolean
    return d ~= nil and d.qui == qui() -- l'uniforme de Jason empêchait les gants de Lucia (29/12)
end)

-- Arme longue portée en public (règle du mod Coffres) : chaque policier qui la voit la remarque peu à peu, avec la même jauge.
-- Coffres dit si l'arme est visible ; on lui répond « vrai » quand un policier en est certain. nil : pas de jauge, à lui de juger.
local ARME_PRES, ARME_LOIN = 8.0, 30.0 -- m
local ARME_VITE, ARME_LENT, ARME_BAISSE = 0.5, 0.12, 0.2 -- par seconde
local armes: { [string]: number } = {}
local arme_t, arme_certain = 0.0, false
vise.exports.provide("infiltration.arme_vue", function(visible: boolean): boolean?
    if not Jauge.active() then
        return nil
    end
    arme_t = if visible then 1.0 else 0
    local oui = arme_certain
    arme_certain = false
    return oui
end)
-- Pour nos autres mods : montrer la jauge sur des personnes. Texte : 32 chiffres hexa de la poignée, puis 2 pour 0 à 100, à la suite.
vise.exports.provide("infiltration.montrer", function(source: string, texte: string): boolean
    local l: { [string]: number } = {}
    for h, n in string.gmatch(texte, "(" .. string.rep("%x", 32) .. ")(%x%x)") do
        l[(string.gsub(h, "%x%x", function(o)
            return string.char(tonumber(o, 16) :: number)
        end))] = (tonumber(n, 16) :: number) / 100
    end
    Jauge.montrer("autre:" .. source, l)
    return Jauge.active()
end)
local function suivre_arme(ped: string, voisins: { string }, dt: number, mission: boolean)
    arme_t = math.max(0, arme_t - dt)
    if arme_t <= 0 and next(armes) == nil then
        return
    end
    local e = d
    local en_service = role ~= nil and e ~= nil and (e.genre == "police" or e.genre == "military") -- l'arme va avec l'uniforme
    local calme = mission or en_service or etoiles(ped) > 0
    local suite: { [string]: number } = {}
    for _, p in voisins do
        if existe(p) and info(p).genre == "police" and not a_terre(p) then
            local n = armes[p] or 0
            local oui, dist, devant = false, 0, false
            if arme_t > 0 and not calme then
                oui, dist, devant = voit(p, ped, ARME_LOIN * Portee.part_vue())
            end
            if oui and devant then
                local part = math.clamp((dist - ARME_PRES) / (ARME_LOIN - ARME_PRES), 0, 1)
                n += (ARME_VITE + (ARME_LENT - ARME_VITE) * part) * dt
            else
                n -= ARME_BAISSE * dt
            end
            if n >= 1 then
                arme_certain = true
                log(string.format("arme remarquée par un policier à %.0f m", dist))
                n = 0
            end
            if n > 0 and not calme then
                suite[p] = n
            end
        end
    end
    armes = suite
    Jauge.montrer("arme", suite)
end

-- Boucle -----------------------------------------------------------------------------------------------
local chrono, porte_t, doute = 0.0, 0.0, 0
local depuis_anim, depuis_remise = 99.0, 99.0 -- secondes depuis la dernière animation, et depuis la dernière tenue remise après elle

-- Certaines animations (« Burpees ») font ressortir vos habits enregistrés : ce n'est pas vous qui vous êtes changé.
-- L'animation finie, on remet la tenue, une seule fois ; incomplète, on rend la tenue 0 entière, jamais un mélange.
-- « attendre », « remise », ou nil si ce n'est pas ce cas-là.
local function apres_animation(ped: string, e: any, porte: any): string?
    if malheur < 60 or depuis_anim >= 6 or depuis_remise < 10 or Tenue.part_base(e.propres, porte) < 0.6 then
        return nil
    end
    if depuis_anim < 1.5 or travail ~= nil then
        return "attendre"
    end
    local voulu = Tenue.composer(porte, e.habits)
    if voulu == nil then
        return nil
    end
    depuis_remise = 0
    log("l'animation a fait ressortir vos habits : on remet la tenue")
    changer(ped, voulu, nil, true, function(res: string)
        depuis_remise = 0
        if res == "ok" then
            log("tenue remise après l'animation")
            return
        end
        log("tenue pas remise (" .. res .. ") : retour à la tenue 0")
        changer(ped, a_vous(ped, e), nil, false, function(r2: string)
            log("tenue 0 : " .. r2)
            if d == e then
                quitter("vos habits, après une animation")
            end
        end)
    end)
    return "remise"
end
-- Une tenue de métier à vous, portée par vos soins. Un polo d'employé ou de vigile ne veut rien dire en pleine rue : seulement près d'un lieu
-- où il sert. Rend « vrai » dès qu'elle est reconnue, même sans effet ici : ce ne sont pas des restes d'uniforme à retirer.
local tenue_t, tenue_vue, tenue_dite = 0.0, false, ""
function Portee.suivre(ped: string, moi: number, pas: number): boolean
    tenue_t += pas
    if tenue_t < 1 then
        return tenue_vue
    end
    tenue_t = 0
    local porte = Tenue.lire(ped)
    if porte == nil then
        return tenue_vue
    end
    local homme = vrai("PED::IS_PED_MALE", "h->b", ped)
    local t = Portee.reconnaitre(porte, homme)
    tenue_vue = t ~= nil
    local dit = if t ~= nil then t.nom else ""
    if dit ~= tenue_dite then
        tenue_dite = dit
        log(if t ~= nil then string.format("tenue reconnue sur vous : %s (%s / %s)", t.nom, t.genre, t.souche) else "plus de tenue reconnue sur vous")
    end
    if t == nil then
        return false
    end
    local habits = Tenue.sans_tete((Tenue.habits(porte, homme)))
    local x, y, z = position(ped)
    local n: Deguisement = { trouvee = t.nom, genre = t.genre, souche = t.souche, groupe = 0, faction = 0, habits = habits, propres = porte,
        qui = moi, grille = (Portee.grillees[cle_tenue(t.genre, t.souche)] or 0) > horloge, x = x or 0, y = y, z = z, age = 0 }
    if x == nil or Portee.SUR_PLACE[t.genre] and not a_portee(n, x, y) then
        return true
    end
    if d ~= nil then -- celui de l'autre personnage
        finir_role("autre personnage")
        ailleurs[d.qui] = d
    end
    d = n
    log("tenue à vous : elle sert ici" .. (if n.grille then ", mais elle est grillée" else ""))
    return true
end
local function a_chaque_image(dt: number)
    horloge += dt
    Liste.tick(dt)
    Transition.avancer(dt)
    local ped = joueur()
    if ped == nil then
        retirer()
        return
    end
    troupe:tick(dt)
    suivre_corps(dt)
    do
        local x, y, z = position(ped)
        Preteur.avancer(dt, x, y, z)
        local a = a_deshabiller
        if a ~= nil then
            a.t += dt
            local ax, ay = position(a.p)
            local loin = x == nil or ax == nil or (ax - x) ^ 2 + (ay - y) ^ 2 > 25 ^ 2
            if a.q == nil or a.q.fini or not existe(a.p) then
                a_deshabiller = nil
            elseif a.q.pret and rhabillage == nil and (loin or Transition.en_cours() or a.t < 6) then
                a_deshabiller = nil -- jamais sous vos yeux
                deshabiller(a.p, a.lui, a.homme, 1, Tenue.copier(a.p))
            end
        end
    end
    rendre_corps(dt, false)
    Jauge.avancer(dt, existe)
    suivre_doublure(dt)
    do
        local e = d
        local x, y = position(ped)
        if e ~= nil and e.trouvee ~= nil then
            e = nil -- pas de sac : ce sont vos habits
        end
        Sac.suivre(dt, e, if e ~= nil and x ~= nil then math.sqrt((x - e.x) ^ 2 + (y - e.y) ^ 2) else 0, log)
    end
    local w = travail
    if w ~= nil then
        w.t += dt
        if w.j.attendre and w.j.pret and w.t >= GESTE_S then
            if not w.cache then
                w.cache = true
                Transition.lancer(log)
            elseif Transition.cachee() then
                w.j.attendre = false
                if w.geste then -- debout pendant le noir : sinon le geste reprenait au retour de l'image
                    w.geste = false
                    appel("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
                end
            end
        end
        local r = w.j.avancer(dt)
        if r ~= nil then
            travail = nil
            pause = 1.5
            if w.geste then
                appel("TASK::CLEAR_PED_TASKS", "h,b->", ped, false) -- il se relève en douceur
            end
            w.fin(r)
        end
        return
    end
    if Transition.en_cours() and rhabillage == nil and (a_deshabiller == nil or a_deshabiller.t > 4) then
        Transition.finir() -- vous êtes habillé, et le corps déshabillé : l'image revient
    end

    -- L'invite se lit à chaque image, le reste quatre fois par seconde.
    local i = invite
    if i ~= nil and not i.carre then
        -- Croix sert aussi à sauter, et le jeu ne garde qu'une action par bouton (relevé le 26/12 : le saut masquait
        -- l'invite, ou l'inverse). Le saut attend tant que l'invite est là. Vaut une image.
        appel("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, SAUT, false)
    end
    if i ~= nil and not i.liste and not invite_dite then
        invite_t += dt
        if invite_t > 1 then
            invite_dite = true
            log(string.format("invite après 1 s : existe %s, prête %s, active %s", tostring(Prompt.exists(i.id)),
                tostring(vrai("PLAYER::_IS_INTERACTION_READY", "i32,b->b", i.id, false)), tostring(not vrai("PLAYER::_IS_INTERACTION_INACTIVE", "i32->b", i.id))))
        end
    end
    local appuye = false
    if i ~= nil and i.liste then
        local bas = Liste.pressee(i.id)
        appuye = bas and i.libre == true -- Croix encore tenue après une course : ne compte pas
        i.libre = i.libre or not bas
    elseif i ~= nil then
        appuye = Prompt.pressed(i.id)
        -- Le jeu n'a pas d'invite à maintenir sur Carré : au simple appui, on attend nous-mêmes que le bouton soit gardé.
        if i.carre and Portee.maintiens[1] == nil then
            local bas = vrai("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, Portee.bouton_corps)
            -- Le jeu peut dire l'appui au moment où l'on appuie ou à celui où l'on relâche : on compte à part le temps tenu.
            Portee.bouton_lu = Portee.bouton_lu or bas
            local tenu = (Portee.tenu or 0) + (if bas then dt else 0)
            i.appui = i.appui or appuye
            if appuye and not Portee.bouton_lu then
                log("bouton du corps illisible : simple appui")
            else
                appuye = i.appui == true and tenu >= Portee.MAINTENIR_S
                if i.appui and not appuye and not bas then
                    log(string.format("TAKE CLOTHES : relâché après %.1f s", tenu))
                    retirer() -- refaite aussitôt, prête pour un nouvel appui
                    return
                end
            end
            Portee.tenu = if bas then tenu else 0
        else
            Portee.tenu = nil
        end
        -- Tenu une seconde sans que la jauge du jeu n'avance : ce modèle-là ne marche pas, on passe au suivant (en dernier, le simple appui).
        if i.carre and not appuye and Portee.maintiens[1] ~= nil then
            local tenu = vrai("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, Portee.bouton_corps)
            local avance = nombre("PLAYER::_GET_PLAYER_HOLD_PROGRESS", "i32->f32", i.id)
            Portee.sourd_t = if tenu and avance <= 0 then (Portee.sourd_t or 0) + dt else 0
            if avance > 0 and not Portee.maintien_vu then
                Portee.maintien_vu = true
                log(string.format("invite à maintenir 0x%08X : le maintien avance", Portee.maintiens[1]))
            end
            if Portee.sourd_t > 1 and not Portee.maintien_vu then
                Portee.sourd_t = 0
                log(string.format("invite à maintenir 0x%08X : tenue sans effet, variante retirée", table.remove(Portee.maintiens, 1)))
                retirer()
                return
            end
        end
    end
    if i ~= nil and appuye then
        retirer()
        if i.sur == "habits" then
            remettre(ped)
        elseif existe(i.sur) and hors_combat(i.sur) then
            prendre(ped, i.sur)
        end
        return
    end
    suivre_pose(ped, dt, role)
    if demande_habits then
        demande_habits = false
        remettre(ped)
        return
    end
    chrono += dt
    pause = math.max(0, pause - dt)
    local arrive = guet_arrive(ped) -- à chaque image
    if chrono < 0.25 and not arrive then
        return
    end
    local pas = chrono
    chrono = 0

    for n = #essais, 1, -1 do
        local q = essais[n]
        q.t -= pas
        if q.ko ~= nil then
            q.ko -= pas
            if q.ko <= 0 then
                q.ko = nil
                appel("TASK::TASK_KNOCKED_OUT", "h,i32,b->", q.p, 600000, false)
                log("essai : à terre")
            end
        end
        if q.jauge ~= nil then
            q.jauge += pas / 18
            if q.jauge >= 1 then
                q.jauge = nil
                Jauge.alerter(q.p)
                log("essai : jauge pleine")
            end
        end
        if q.t <= 0 or not existe(q.p) then
            troupe:release(q.p)
            table.remove(essais, n)
        end
    end
    local montres: { [string]: number } = {}
    for _, q in essais do
        if q.jauge ~= nil then
            montres[q.p] = q.jauge
        end
    end
    Jauge.montrer("essai", montres)
    if essai_anim ~= nil then
        essai_anim -= pas
        if essai_anim <= 0 then
            essai_anim = nil
            appel("TASK::CLEAR_PED_TASKS", "h,b->", ped, false)
        end
    end
    if travail == nil and Portee.autre_partie() then
        malheur, depuis_anim = 0, 99 -- le jeu vous habille : rien à remettre
    end
    if reprise ~= nil then
        reprendre(ped, pas)
    end

    local mission = en_mission()
    if d ~= nil and d.trouvee == nil and d.qui == qui() and travail == nil and rhabillage == nil and not mission and not Transition.en_cours() then
        Collection.ajouter(ped, d.habits, tostring(d.qui), pas, log)
    end
    Portee.veiller(ped, pas)
    local voisins = autour(ped)
    guetter(ped, voisins)
    suivre_arme(ped, voisins, pas, mission)
    local e = d
    do
        local ok, idx = appel("PLAYER::GET_PLAYER_INDEX", "->i32")
        local ko = ok and vrai("PLAYER::IS_PLAYER_DEAD", "i32->b", idx) or vrai("PLAYER::IS_PLAYER_BEING_ARRESTED", "h,b->b", ped, false)
        malheur = if ko then 0 else malheur + pas
        local moi = qui()
        depuis_perso = if moi ~= perso_vu then 0 else depuis_perso + pas
        perso_vu = moi
        -- Chacun son déguisement : celui de l'autre est mis de côté dès que ce personnage en a un à lui.
        if ailleurs[moi] ~= nil and travail == nil and depuis_perso > 1 and (e == nil or e.qui ~= moi) then
            local l = ailleurs[moi]
            ailleurs[moi] = nil
            if e ~= nil then
                finir_role("autre personnage")
                ailleurs[e.qui] = e
            end
            d, e = l, l
            ranger()
        end
        -- La demande est tenue par le déguisement lui-même : elle attend le retour de son personnage (28/12).
        if e ~= nil and moi == e.qui then
            e.modele = e.modele or modele_de(ped)
        end
        local reconnue = false
        if (e == nil or e.qui ~= moi) and reprise == nil and travail == nil and not mission and malheur > 3 and depuis_perso > 2 then
            reconnue = Portee.suivre(ped, moi, pas)
            e = d
        end
    end
    if e ~= nil then
        local meme = qui() == e.qui
        -- Une garde-robe, une boutique ou une mission vous ont changé : le déguisement s'arrête de lui-même.
        porte_t += pas
        depuis_remise += pas
        depuis_anim = if travail == nil and vrai("PED::IS_PED_USING_ANY_SCENARIO", "h,b->b", ped, false) then 0 else depuis_anim + pas
        if meme and porte_t >= 1 then
            porte_t = 0
            local porte = Tenue.lire(ped)
            local change = false
            if porte ~= nil and e.trouvee ~= nil then
                local t = Portee.reconnaitre(porte, vrai("PED::IS_PED_MALE", "h->b", ped))
                local x, y = position(ped)
                change = t == nil or t.genre ~= e.genre or t.souche ~= e.souche or Portee.SUR_PLACE[e.genre] == true and x ~= nil and not a_portee(e, x, y)
            elseif porte ~= nil then
                local manque = Tenue.part_base(e.habits, porte) < 0.5 or Tenue.entamee(e.habits, porte)
                change = manque and Tenue.remplacee(e.habits, porte)
                -- Une pièce ôtée à la roue : le mod ne touche à rien, vous n'êtes juste plus crédible tant qu'elle manque.
                local otee = manque and not change
                if otee ~= (e.otee == true) then
                    e.otee = otee
                    log(if otee then "une partie de la tenue est ôtée : pas de déguisement en attendant" else "tenue complète de nouveau")
                end
            end
            doute = if change then doute + 1 else 0
            -- Garde-robe, boutique : on n'insiste pas, le déguisement s'arrête là. Un chapeau ou des lunettes n'y changent rien.
            local suite = if doute >= 2 and porte ~= nil and e.trouvee == nil then apres_animation(ped, e, porte) else nil
            if suite == "remise" then
                doute = 0
            elseif doute >= 2 and porte ~= nil and suite == nil and travail == nil then
                doute = 0
                log("porté : " .. Tenue.ecrire(porte) .. " ; tenue : " .. Tenue.ecrire(e.habits))
                quitter(if e.trouvee ~= nil then "plus dans cette tenue, ou loin des lieux où elle sert" else "vous avez changé de vêtements")
                return
            end
        end
        local cherche = etoiles(ped) > 0
        if role ~= nil and role.ped ~= ped then
            finir_role("autre personnage")
        end
        if role ~= nil and cherche then
            demasquer(ped, nil, "recherché par la police", voisins)
        elseif role ~= nil and (mission or not meme) then
            finir_role(if mission then "mission" else "autre personnage")
        elseif role ~= nil and e.otee then
            finir_role("tenue incomplète")
        elseif role == nil and not mission and meme and not e.grille and not cherche and not e.otee then
            commencer_role(ped, e)
        end
        suivre_lieu(ped, e)
        if not Transition.en_cours() then -- au noir : personne ne vous juge
            dire_acces(ped, pas)
            surveiller(ped, voisins, pas)
        end
    end

    if mission or pause > 0 or Transition.en_cours() or en_vehicule(ped) or vrai("PED::IS_PED_IN_MELEE_COMBAT", "h->b", ped) then
        retirer()
        return
    end
    -- Croix sert aussi à courir : pas d'invite sur Croix tant que vous passez en courant. Celle du corps est sur Carré : elle reste.
    local court = nombre("ENTITY::GET_ENTITY_SPEED", "h->f32", ped) > 2.2
    local corps = chercher_corps(ped, voisins)
    -- Vos habits, si vous êtes au sac et qu'aucun autre corps n'est plus près : plus besoin de s'éloigner et de revenir, trois secondes suffisent.
    local s = d
    if s ~= nil and s.trouvee == nil and qui() == s.qui then
        s.age += pas
        local x, y, z = position(ped)
        local ds = if x ~= nil and math.abs(z - s.z) < 1.8 then math.sqrt((x - s.x) ^ 2 + (y - s.y) ^ 2) else 99
        local dc = 99.0
        if corps ~= nil and x ~= nil then
            local cx, cy = position(corps)
            dc = if cx ~= nil then math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2) else 99
        end
        if s.age > 3 and ds < 1.6 and ds < dc and not court then
            if invite == nil or invite.sur ~= "habits" then
                log("invite du sac")
            end
            montrer("habits", function()
                return Prompt.at(s.x, s.y, s.z - 0.6, Liste.texte("Take your clothes back"))
            end)
            return
        end
        -- Coffre ouvert d'une de vos voitures : comme au sac. Le bouton habituel y est au jeu : notre ligne va dans sa liste.
        local c = if corps == nil and s.age > 3 and not court and x ~= nil then Sac.coffre.ici(x, y, z) else nil
        if c ~= nil then
            local i2 = invite
            if i2 ~= nil and i2.sur == "habits" and (not i2.liste or Liste.existe(i2.id)) then
                return
            end
            retirer()
            log("invite du coffre")
            local id, err = Liste.creer(Liste.texte("Take your clothes back"), CROIX_LISTE)
            if id ~= nil then
                invite = { id = id, sur = "habits", liste = true, libre = false }
                invite_t = 0
            else
                log("invite de la liste impossible : " .. tostring(err))
                montrer("habits", function()
                    return Prompt.at(c.x, c.y, c.z + 0.3, Liste.texte("Take your clothes back"))
                end)
            end
            return
        end
    end
    if corps ~= nil and not corps_refuse then
        if invite ~= nil and invite.sur == corps and (invite.liste or Prompt.exists(invite.id)) then
            return
        end
        retirer()
        local id = creer_au_corps(corps)
        if id ~= nil then
            invite = { id = id, sur = corps, carre = true }
            invite_t = 0
            return
        end
        corps_refuse = true
        log("invite au corps refusée : dans la liste")
    end
    if corps ~= nil and not court then
        if invite == nil or invite.sur ~= corps or not invite.liste or not Liste.existe(invite.id) then
            retirer()
            local id, err = Liste.creer(Liste.texte("Take clothes"), CROIX_LISTE)
            if id ~= nil then
                invite = { id = id, sur = corps, liste = true, libre = false }
                invite_t = 0
            else
                log("invite de la liste impossible : " .. tostring(err))
                pause = 5
            end
        end
        return
    end
    retirer()
end
vise.on_tick(function(dt: number)
    local ok, err = pcall(a_chaque_image, dt)
    if not ok then
        Transition.finir() -- jamais d'écran laissé au noir
        error(err, 0)
    end
end)

vise.on_unload(function()
    pcall(Liste.rendre)
    local moi = joueur()
    if moi ~= nil then
        cesser_pose(moi)
    end
    if travail ~= nil then
        travail.j.annuler()
    end
    Transition.finir()
    Sac.enlever()
    rendre_corps(0, true)
    if doublure ~= nil then
        renvoyer(doublure)
    end
    if rhabillage ~= nil then
        rhabillage.j.annuler()
        Tenue.rendre(rhabillage.copie)
    end
    Jauge.fermer()
    Preteur.fermer()
    finir_role("script rechargé")
    Portee.reprendre_laisse("script rechargé")
    retirer()
    if d ~= nil then
        Tenue.rendre(d.copie)
    end
    for _, q in essais do
        pcall(function()
            troupe:release(q.p)
        end)
    end
end)
Jauge.demarrer(log)
log(string.format("prêt : %d modèles en tenue, %d invite(s) à maintenir, autre bouton %s", (function()
    local n = 0
    for _ in PAR_MODELE do
        n += 1
    end
    return n
end)(), #definitions, if autre_bouton then "trouvé" else "introuvable"))
