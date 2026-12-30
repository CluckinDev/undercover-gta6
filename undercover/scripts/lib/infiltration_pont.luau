--!strict
-- Le pont vers la partie native. Sous Windows, undercover.asi s'annonce (« direct ») et reçoit des événements VISE ;
-- sous Linux, libundercover.so lit le fichier de vise.storage.
local Pont = {}

local MORCEAU = 4000 -- VISE refuse une chaîne d'événement de plus de 4 Kio
local EVENEMENT = { acces = "undercover.acces", jauge = "undercover.suivis" }
local direct = false

vise.events.on("undercover.jauge", function(m: any)
    direct = type(m) == "table" and m.direct == true
end)

function Pont.dire(cle: string, texte: string)
    if not direct then
        pcall(vise.storage.set, cle, texte)
        return
    end
    local morceaux: { string } = {}
    for i = 1, #texte, MORCEAU do
        table.insert(morceaux, string.sub(texte, i, i + MORCEAU - 1))
    end
    pcall(vise.events.emit, EVENEMENT[cle], morceaux)
end

return Pont
