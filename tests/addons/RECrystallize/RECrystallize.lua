-- Prices in copper by item ID. Items without an entry have no price.
RECrystallize_Prices = {}

RECrystallize = { Config = { LastScan = 0 } }

function RECrystallize_PriceCheckItemID(itemID)
    return RECrystallize_Prices[itemID]
end

function RECrystallize_PriceCheck(link)
    return RECrystallize_Prices[C_Item.GetItemIDForItemInfo(link)]
end
