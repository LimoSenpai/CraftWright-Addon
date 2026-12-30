-- The item tooltip and the "Equipped" boxes of a list, placed so that they do not cover its text.
-- They stay in place while you go down the list; only what is in them changes. The placing is the
-- one from BiSmith.
local Craftwright = select(2, ...)

Craftwright.ItemTooltip = {}
local ItemTooltip = Craftwright.ItemTooltip

local GAP = 6
local CLOSE_DELAY = 0.1 -- Long enough to get from one row to the next

local owner, area, leaving -- The row the tooltip is for, and how long the mouse has been off it
local placedFor, chosen -- The area's place, and the spot each "Equipped" box got there
local sizes = {} -- What the last placing was made for

-------------------------------------------------------------------------------
-- Where the boxes go. Knows nothing about frames: only rectangles, in pixels
-- from the bottom left of the screen.
-------------------------------------------------------------------------------

local function Overlap(a, b)
    local width = math.min(a.left + a.width, b.left + b.width) - math.max(a.left, b.left)
    local height = math.min(a.top, b.top) - math.max(a.top - a.height, b.top - b.height)
    return math.max(width, 0) * math.max(height, 0)
end

-- screen: width and height. keep: left, top, width and height of what stays visible.
-- boxes: width and height of the item's box, then of each "Equipped" box. Returns their places.
-- spots: the spot each box had last time. It is kept while it is as good as any other.
function ItemTooltip.PlaceBoxes(screen, keep, boxes, gap, spots)
    local right = screen.width - keep.left - keep.width >= keep.left
    local placed = {}

    local function Place(box, left, top)
        return {
            left = math.max(0, math.min(left, screen.width - box.width)),
            top = math.min(screen.height, math.max(top, box.height)),
            width = box.width,
            height = box.height,
        }
    end
    local function Beside(box, other, onRight, top)
        return Place(box, onRight and other.left + other.width + gap or other.left - gap - box.width, top)
    end

    -- The item goes on the side with more room, whatever its size, so it never changes sides
    placed[1] = Beside(boxes[1], keep, right, keep.top)

    for i = 2, #boxes do
        local box, options = boxes[i], {}
        -- Best first: further out, on the other side, below another box
        local places = {}
        for n = i - 1, 1, -1 do
            places['out' .. n] = Beside(box, placed[n], placed[n].left >= keep.left, keep.top)
            table.insert(options, 'out' .. n)
        end
        places.other = Beside(box, keep, not right, keep.top)
        table.insert(options, 'other')
        for n = i - 1, 1, -1 do
            local above = placed[n]
            places['below' .. n] = Place(box, above.left, above.top - above.height - gap)
            table.insert(options, 'below' .. n)
        end

        -- When nothing fits: rather over the list than over another box
        local best, least
        local function Try(name)
            local place = places[name]
            if not place then
                return
            end
            local covered = Overlap(place, keep)
            for _, other in ipairs(placed) do
                covered = covered + Overlap(place, other) * 1000
            end
            if not least or covered < least then
                best, least = name, covered
            end
        end
        Try(spots[i])
        for _, name in ipairs(options) do
            Try(name)
        end
        spots[i] = best
        placed[i] = places[best]
    end
    return placed
end

-------------------------------------------------------------------------------
-- The real tooltips
-------------------------------------------------------------------------------

-- The item's tooltip and the "Equipped" boxes that are open
local function Tips()
    local tips = { GameTooltip }
    for _, tip in ipairs(GameTooltip.shoppingTooltips or {}) do
        if tip:IsShown() then
            table.insert(tips, tip)
        end
    end
    return tips
end

local function IsOurs()
    return owner ~= nil and GameTooltip:GetOwner() == owner
end

-- The game hides some sizes from addons while you fight. Then it can't be calculated with.
local function Known(...)
    for i = 1, select('#', ...) do
        local value = select(i, ...)
        if (issecretvalue and issecretvalue(value)) or not value then
            return false
        end
    end
    return true
end

-- The size in pixels. The "Equipped" label sticks out above its box.
local function Measure(tip)
    local width, height, scale = tip:GetWidth(), tip:GetHeight(), tip:GetEffectiveScale()
    if not Known(width, height, scale) then
        return nil
    end
    local label = tip.CompareHeader
    local extra = label and label:IsShown() and label:GetHeight() or 0
    if not Known(extra) then
        extra = 0
    end
    return { width = width * scale, height = (height + extra) * scale, label = extra * scale, scale = scale }
end

local function PlaceTips()
    local tips, boxes = Tips(), {}
    for i, tip in ipairs(tips) do
        boxes[i] = Measure(tip)
        if not boxes[i] then
            return
        end
    end

    local keep = area()
    local screenScale = UIParent:GetEffectiveScale()
    local screen = { width = UIParent:GetWidth() * screenScale, height = UIParent:GetHeight() * screenScale }
    local gap = GAP * screenScale
    local key = table.concat({ keep.left, keep.top, keep.width, keep.height }, ' ')
    if key ~= placedFor then
        placedFor, chosen = key, {}
    end

    -- When the boxes don't fit beside each other they are stacked, which may need more height.
    local wide, tall = 0, 0
    for _, box in ipairs(boxes) do
        wide, tall = wide + box.width + gap, tall + box.height + gap
    end
    if wide > screen.width - keep.left - keep.width then
        local top = math.max(keep.top, math.min(screen.height, tall))
        keep = { left = keep.left, width = keep.width, top = top, height = keep.height + top - keep.top }
    end

    local spots = ItemTooltip.PlaceBoxes(screen, keep, boxes, gap, chosen)
    for i, tip in ipairs(tips) do
        local box, spot = boxes[i], spots[i]
        tip:ClearAllPoints()
        tip:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', spot.left / box.scale, (spot.top - box.label) / box.scale)
    end
end

-- Other addons add their lines later, and items may still be loading, so the sizes can change
-- while the tooltip is open.
local function SizesChanged()
    local tips, changed = Tips(), false
    for i = 1, 3 do
        local box = tips[i] and Measure(tips[i])
        local size = box and box.width .. ' ' .. box.height .. ' ' .. box.scale
        if size ~= sizes[i] then
            sizes[i], changed = size, true
        end
    end
    return changed
end

local function Close()
    if IsOurs() then
        local tips = Tips()
        GameTooltip:Hide()
        -- The next one to use them starts without our places
        for i = 2, #tips do
            tips[i]:ClearAllPoints()
        end
    end
    owner, leaving = nil, nil
end

local watcher = CreateFrame('Frame')
watcher:Hide()
watcher:SetScript('OnUpdate', function(self, elapsed)
    if leaving then
        leaving = leaving + elapsed
    end
    if not IsOurs() or not owner:IsVisible() or not GameTooltip:IsShown() or (leaving and leaving >= CLOSE_DELAY) then
        Close()
        self:Hide()
    elseif SizesChanged() then
        PlaceTips()
    end
end)

-- The game puts the "Equipped" boxes next to the tooltip itself, so ours comes after that.
hooksecurefunc(TooltipComparisonManager, 'AnchorShoppingTooltips', function()
    if IsOurs() then
        PlaceTips()
    end
end)

-- GetArea: returns the rectangle the tooltip leaves free, as PlaceBoxes takes it.
function ItemTooltip.Show(frame, itemID, GetArea)
    owner, area, leaving = frame, GetArea, nil
    GameTooltip:SetOwner(frame, 'ANCHOR_NONE')
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint('TOPLEFT', frame, 'TOPRIGHT') -- Only until its size is known
    GameTooltip:SetItemByID(itemID)
    GameTooltip:Show()
    PlaceTips()
    SizesChanged()
    watcher:Show()
end

function ItemTooltip.Hide(frame)
    if frame == owner then
        leaving = 0
    end
end
