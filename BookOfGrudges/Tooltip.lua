local addonName, ns = ...

-- Adds the grudge to a player's tooltip.
local function addGrudge(tooltip, unit)
    if not ns.book or not unit or not ns.Readable(unit) then return end
    local isPlayer = UnitIsPlayer(unit)
    if not ns.Readable(isPlayer) or not isPlayer then return end
    local e = ns.Get((ns.UnitKey(unit)))
    if not e then return end
    tooltip:AddLine("Grudge: " .. (e.note ~= "" and e.note or "(no note)"), 1, 0.25, 0.25, true)
    tooltip:AddLine("  " .. e.by .. ", " .. date("%Y-%m-%d", e.ts), 0.6, 0.6, 0.6)
    tooltip:Show() -- resize to fit the new lines
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
        if not tooltip.GetUnit then return end
        local _, unit = tooltip:GetUnit()
        addGrudge(tooltip, unit)
    end)
else
    GameTooltip:HookScript("OnTooltipSetUnit", function(tooltip)
        local _, unit = tooltip:GetUnit()
        addGrudge(tooltip, unit)
    end)
end
