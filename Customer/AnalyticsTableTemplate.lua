local Craftwright = select(2, ...)

local LID = Craftwright.CONST.TEXT;
local function L(id)
    return Craftwright.LOCAL:GetText(id);
end

Craftwright.AnalyticsTableSortOrder = EnumUtil.MakeEnum(
    "ItemName",
    "ProfessionName",
    "TotalSeen",
    "TotalSeenFiltered",
    "AveragePerDay",
    "PeakPerHour",
    "MedianPerCustomer",
    "MedianPerCustomerFiltered"
);

CraftwrightAnalyticsTableConstants = {};
CraftwrightAnalyticsTableConstants.StandardPadding = 10;
CraftwrightAnalyticsTableConstants.NoPadding = 0;
CraftwrightAnalyticsTableConstants.ItemName = {
    Width = 330,
    Padding = CraftwrightAnalyticsTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightAnalyticsTableConstants.NoPadding,
    RightCellPadding = CraftwrightAnalyticsTableConstants.NoPadding
};
CraftwrightAnalyticsTableConstants.ProfessionName = {
    Width = 210,
    NarrowWidth = 130,
    Padding = CraftwrightAnalyticsTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightAnalyticsTableConstants.NoPadding,
    RightCellPadding = CraftwrightAnalyticsTableConstants.NoPadding
}
CraftwrightAnalyticsTableConstants.TotalSeen = {
    Width = 90,
    NarrowWidth = 55,
    Padding = CraftwrightAnalyticsTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightAnalyticsTableConstants.NoPadding,
    RightCellPadding = CraftwrightAnalyticsTableConstants.NoPadding
};
CraftwrightAnalyticsTableConstants.TotalSeenFiltered = {
    Width = 90,
    NarrowWidth = 70,
    Padding = CraftwrightAnalyticsTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightAnalyticsTableConstants.NoPadding,
    RightCellPadding = CraftwrightAnalyticsTableConstants.NoPadding
};
CraftwrightAnalyticsTableConstants.AveragePerDay = {
    Width = 90,
    NarrowWidth = 75,
    Padding = CraftwrightAnalyticsTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightAnalyticsTableConstants.NoPadding,
    RightCellPadding = CraftwrightAnalyticsTableConstants.NoPadding
};
CraftwrightAnalyticsTableConstants.PeakPerHour = {
    Width = 100,
    NarrowWidth = 90,
    Padding = CraftwrightAnalyticsTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightAnalyticsTableConstants.NoPadding,
    RightCellPadding = CraftwrightAnalyticsTableConstants.NoPadding
};
CraftwrightAnalyticsTableConstants.MedianPerCustomer = {
    Width = 100,
    NarrowWidth = 85,
    Padding = CraftwrightAnalyticsTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightAnalyticsTableConstants.NoPadding,
    RightCellPadding = CraftwrightAnalyticsTableConstants.NoPadding
};
CraftwrightAnalyticsTableConstants.MedianPerCustomerFiltered = {
    Width = 140,
    NarrowWidth = 125,
    Padding = CraftwrightAnalyticsTableConstants.StandardPadding,
    LeftCellPadding = CraftwrightAnalyticsTableConstants.NoPadding,
    RightCellPadding = CraftwrightAnalyticsTableConstants.NoPadding
};

local function TooltipText(sortOrder)
    if sortOrder == Craftwright.AnalyticsTableSortOrder.ItemName then
        return L(LID.ANALYTICS_ITEM_TOOLTIP)
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.ProfessionName then
        return L(LID.ANALYTICS_PROFESSION_TOOLTIP)
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.TotalSeen then
        return L(LID.ANALYTICS_TOTAL_TOOLTIP)
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.TotalSeenFiltered then
        return L(LID.ANALYTICS_REPEAT_TOOLTIP)
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.AveragePerDay then
        return L(LID.ANALYTICS_AVERAGE_TOOLTIP)
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.PeakPerHour then
        return L(LID.ANALYTICS_PEAK_TOOLTIP)
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.MedianPerCustomer then
        return L(LID.ANALYTICS_MEDIAN_TOOLTIP)
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.MedianPerCustomerFiltered then
        return L(LID.ANALYTICS_MEDIAN_TOOLTIP_FILTERED)
    end
end

local function HeaderName(sortOrder)
    if sortOrder == Craftwright.AnalyticsTableSortOrder.ItemName then
        return PROFESSIONS_COLUMN_HEADER_ITEM;
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.ProfessionName then
        return L("Profession");
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.TotalSeen then
        return L("Total");
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.TotalSeenFiltered then
        return L("Repeat");
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.AveragePerDay then
        return L("Avg Per Day");
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.PeakPerHour then
        return L("Peak Per Hour");
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.MedianPerCustomer then
        return L("Median Per Customer");
    elseif sortOrder == Craftwright.AnalyticsTableSortOrder.MedianPerCustomerFiltered then
        return L("Median Per Customer Filtered");
    end
end

CraftwrightAnalyticsTableHeaderStringMixin = CreateFromMixins(CraftwrightCrafterTableHeaderStringMixin);

function CraftwrightAnalyticsTableHeaderStringMixin:OnEnter()
    local text = TooltipText(self.sortOrder);
    if text == nil then
        return
    end

    GameTooltip:SetOwner(self, "ANCHOR_TOP");
    GameTooltip_SetTitle(GameTooltip, HeaderName(self.sortOrder));
    GameTooltip_AddBlankLineToTooltip(GameTooltip);
    GameTooltip:AddLine(text, 1, 1, 1, true);
    GameTooltip:Show();
end

function CraftwrightAnalyticsTableHeaderStringMixin:OnLeave()
    GameTooltip:Hide();
end

CraftwrightAnalyticsTableBuilderMixin = CreateFromMixins(CraftwrightTableBuilderMixin,
    { header_template = "CraftwrightAnalyticsTableHeaderStringTemplate" });

function CraftwrightAnalyticsTableBuilderMixin:GetHeaderNameFromSortOrder(sortOrder)
    return HeaderName(sortOrder);
end

CraftwrightAnalyticsCellItemNameMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightAnalyticsCellItemNameMixin:Populate(rowData)
    local itemInfo = rowData.item;

    -- The item is already loaded because we loaded it to generate this table row's source data.
    local item = Item:CreateFromItemID(itemInfo.itemID);
    local icon = item:GetItemIcon();
    self.Icon:SetTexture(icon);

    local qualityColor = item:GetItemQualityColor().color;
    local itemName = qualityColor:WrapTextInColorCode(item:GetItemName());
    self.Text:SetText(itemName);
end

CraftwrightAnalyticsTableCellProfessionNameMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightAnalyticsTableCellProfessionNameMixin:Populate(rowData)
    local itemInfo = rowData.item;
    self.Text:SetText(itemInfo.profession);
end

CraftwrightAnalyticsTableCellTotalSeenMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightAnalyticsTableCellTotalSeenMixin:Populate(rowData)
    local itemInfo = rowData.item;
    self.Text:SetText(itemInfo.totalSeen);
end

CraftwrightAnalyticsTableCellTotalSeenFilteredMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightAnalyticsTableCellTotalSeenFilteredMixin:Populate(rowData)
    local itemInfo = rowData.item;
    self.Text:SetText(itemInfo.totalSeenFiltered);
end

CraftwrightAnalyticsTableCellAveragePerDayMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightAnalyticsTableCellAveragePerDayMixin:Populate(rowData)
    local itemInfo = rowData.item;
    self.Text:SetText(string.format("%.2f", itemInfo.averagePerDay));
end

CraftwrightAnalyticsTableCellPeakPerHourMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightAnalyticsTableCellPeakPerHourMixin:Populate(rowData)
    local itemInfo = rowData.item;
    self.Text:SetText(itemInfo.peakPerHour);
end

CraftwrightAnalyticsTableCellMedianPerCustomerMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightAnalyticsTableCellMedianPerCustomerMixin:Populate(rowData)
    local itemInfo = rowData.item;
    self.Text:SetText(itemInfo.medianPerCustomer);
end

CraftwrightAnalyticsTableCellMedianPerCustomerFilteredMixin = CreateFromMixins(TableBuilderCellMixin);

function CraftwrightAnalyticsTableCellMedianPerCustomerFilteredMixin:Populate(rowData)
    local itemInfo = rowData.item;
    self.Text:SetText(itemInfo.medianPerCustomerFiltered);
end
