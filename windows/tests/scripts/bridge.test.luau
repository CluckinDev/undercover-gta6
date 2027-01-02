--!strict
-- The bridge between the scripts and the native part: a file for Linux, events once undercover.asi has said it is there.
local T = require("vise_test")
local Pont = require("infiltration_pont")

T.test("without the plugin the message goes to the file", function()
    Pont.dire("acces", "1;1;AAAA0001")
    T.equal(#T.events("undercover.acces"), 0)
end)

T.test("with the plugin it goes out as an event", function()
    vise.events.emit("undercover.jauge", { branche = true, direct = true, vus = "" })
    T.clear_events()
    Pont.dire("acces", "2;1;AAAA0001")
    Pont.dire("jauge", "3;00")
    local a, j = T.events("undercover.acces"), T.events("undercover.suivis")
    T.equal(#a, 1)
    T.equal(a[1].payload, { "2;1;AAAA0001" })
    T.equal(j[1].payload, { "3;00" })
end)

T.test("a long message is cut and stays whole", function()
    T.clear_events()
    local long = "4;1;" .. string.rep("AAAA0001,", 900)
    Pont.dire("acces", long)
    local p = T.events("undercover.acces")[1].payload
    T.equal(#p, 3)
    T.equal(table.concat(p), long)
end)
