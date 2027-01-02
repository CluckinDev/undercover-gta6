--!strict
-- Une tenue prise à quelqu'un devient à vous : garde-robe, et page « Clothes » de la roue (Leonida Outfitters), qui écarte ce
-- qui n'est pas à vous. C'est la garde-robe du jeu, enregistrée avec la partie. Une pièce par passage, vérifiée au passage d'après.
local Collection = {}
local ESSAIS = 3
local ATTENTE = 3.0 -- s : le jeu met la pièce en file ; on ne redemande pas avant, pour ne jamais l'avoir deux fois
local attente = 0.0
local essais: { [string]: number } = {} -- personnage et pièce -> demandes faites

local MARQUE = 0x143EAE9ED -- marque de type que le code du jeu compare (1.0.2.1), comme dans Lost Weapons ; vérifiée avant chaque appel
local AUCUN = string.rep("\0", 16)

local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end
local function place_de(kit: number): number
    local ok, p = appel("VISE::_WARDROBE_SLOT_OF", "u64->u32", kit)
    return if ok and type(p) == "number" then p % 4294967296 else 0
end
-- L'ajout du jeu lui-même, celui de ses boutiques.
local function demander(inv: number, kit: number, parent: string, place: number): (boolean, string)
    local okm, m = pcall(vise.memory.read, MARQUE, 8)
    if not okm or m == nil or buffer.readu32(m, 0) ~= 0xDF027728 or buffer.readu32(m, 4) ~= 0xD21B3990 then
        return false, "marque de type introuvable"
    end
    local b = buffer.create(0x50)
    buffer.writeu32(b, 0, (MARQUE - 0x10) % 4294967296)
    buffer.writeu32(b, 4, (MARQUE - 0x10) // 4294967296)
    buffer.writeu32(b, 0x08, 0xE4DF46D5)
    buffer.writeu32(b, 0x24, kit)
    buffer.writei32(b, 0x28, 1)
    buffer.writestring(b, 0x2C, parent)
    buffer.writeu32(b, 0x3C, place)
    buffer.writeu32(b, 0x40, 0xFFFFFFFF)
    local ok, r = appel("INVENTORY::_INVENTORY_ADD_ITEM_BY_GUID", "i32,buf->i32", inv, b)
    return ok, tostring(r)
end

local function a_vous(kit: number): boolean?
    local ok, oui = pcall(vise.native.call, "VISE::_WARDROBE_HAS_ITEM", "u32,u32->b", 0, kit)
    if not ok or type(oui) ~= "boolean" then
        return nil
    end
    return oui
end

-- La garde-robe, c'est là où le jeu range déjà un de vos vêtements ; son emplacement doit être celui que VISE annonce.
local function garde_robe(ped: string, log: (string) -> ()): { inv: number, parent: string }?
    local oki, inv = appel("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", ped)
    if not oki or type(inv) ~= "number" or inv == 0 or inv == -1 then
        return nil
    end
    local okc, combien = appel("VISE::_WARDROBE_ITEM_COUNT", "u32->u32", 0)
    local dit = 0
    for n = 0, math.min(if okc and type(combien) == "number" then combien else 0, 400) - 1 do
        local okk, k = appel("VISE::_WARDROBE_GET_ITEM", "u32,u32->u32", 0, n)
        local kit = if okk and type(k) == "number" then k % 4294967296 else 0
        local attendu = if kit ~= 0 then place_de(kit) else 0
        if attendu == 0 then
            continue
        end
        local sortie = buffer.create(16)
        local ok, trouve = appel("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID", "i32,buf,u32,u32,buf->b", inv, buffer.create(16), kit, 0xA1212100, sortie)
        local id = buffer.tostring(sortie)
        if ok and trouve == true and id ~= AUCUN then
            local f = buffer.create(80)
            local okf, oui = appel("INVENTORY::INVENTORY_GET_INVENTORY_ITEM", "i32,buf,buf,b->b", inv, buffer.fromstring(id), f, false)
            local parent = buffer.readstring(f, 0x14, 16)
            if okf and oui == true and buffer.readu32(f, 0x10) == kit and parent ~= AUCUN and buffer.readu32(f, 0x24) == attendu then
                log(string.format("collection : garde-robe trouvée par %08X, rangé en %08X", kit, attendu))
                return { inv = inv, parent = parent }
            elseif dit < 3 then
                dit += 1
                log(string.format("collection : repère %08X écarté (%s, rangé en %08X, attendu %08X)", kit, tostring(oui), buffer.readu32(f, 0x24), attendu))
            end
        end
    end
    return nil
end

-- Vrai s'il reste quelque chose à faire.
function Collection.ajouter(ped: string, habits: { any }, qui: string, dt: number, log: (string) -> ()): boolean
    attente -= dt
    if attente > 0 then
        return true
    end
    for _, p in habits do
        local kit = p.kit % 4294967296
        local cle = qui .. ":" .. kit
        local n = essais[cle] or 0
        if p.corps == true or n > ESSAIS then
            continue
        end
        local oui = a_vous(kit)
        if oui == nil then
            return false -- fonction absente
        elseif oui then
            if n > 0 then
                log(string.format("collection : %08X est à vous", kit))
            end
            essais[cle] = ESSAIS + 1
            continue
        end
        if n >= ESSAIS then
            essais[cle] = ESSAIS + 1
            log(string.format("collection : %08X refusé par le jeu", kit))
            continue
        end
        local place = place_de(kit)
        if place == 0 then
            essais[cle] = ESSAIS + 1
            log(string.format("collection : %08X n'a pas de place dans la garde-robe", kit))
            continue
        end
        essais[cle] = n + 1
        attente = ATTENTE
        local ou = garde_robe(ped, log)
        if ou == nil then
            log(string.format("collection : garde-robe introuvable, rien d'ajouté (%s articles)", tostring(select(2, appel("VISE::_WARDROBE_ITEM_COUNT", "u32->u32", 0)))))
            essais[cle] = ESSAIS + 1
            return true
        end
        local fait, r = demander(ou.inv, kit, ou.parent, place)
        log(string.format("collection : %08X demandé au jeu (%s, %s)", kit, tostring(fait), r))
        return true
    end
    return false
end
-- Oublier les essais : autre partie, pièces vendues...
function Collection.oublier()
    table.clear(essais)
end
return Collection
