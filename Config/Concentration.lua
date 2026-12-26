-- This file is almost entirely lifted from CraftSim ConcentrationData.lua
local Craftwright = select(2, ...)

--[[
local skillLineID = C_TradeSkillUI.GetProfessionChildSkillLineID()
local currencyID = C_TradeSkillUI.GetConcentrationCurrencyID(skillLineID)
local concentrationData = Craftwright.ConcentrationData(currencyID)
]]

---@class Craftwright.ConcentrationData
---@overload fun(currencyID : number): Craftwright.ConcentrationData
Craftwright.ConcentrationData = Craftwright.Object:extend()

---@param currencyID number
function Craftwright.ConcentrationData:new(currencyID)
    self.currencyID = currencyID

    local currencyInfo = C_CurrencyInfo.GetCurrencyInfo(self.currencyID)
    self.lastUpdated = GetServerTime() -- is in seconds with ms precision
    self.amount = currencyInfo and currencyInfo.quantity or 0
    self.maxQuantity = currencyInfo and currencyInfo.maxQuantity or 0
    self.rechargingDurationMS = currencyInfo and currencyInfo.rechargingCycleDurationMS or 0
end

---@return Craftwright.ConcentrationData
function Craftwright.ConcentrationData:Copy()
    local copy = Craftwright.ConcentrationData(self.currencyID)
    copy.lastUpdated = self.lastUpdated
    copy.amount = self.amount
    copy.rechargingDurationMS = self.rechargingDurationMS
    copy.maxQuantity = self.maxQuantity
    return copy
end

function Craftwright.ConcentrationData:GetCurrentAmount()
    local timeDiff = GetServerTime() - self.lastUpdated
    local fullCyclesCompletedSinceUpdate = timeDiff / (self.rechargingDurationMS / 1000)
    return math.min(self.maxQuantity, self.amount + fullCyclesCompletedSinceUpdate)
end

---@param concentrationValue number
---@return number time in seconds with ms precision
function Craftwright.ConcentrationData:GetTimeUntil(concentrationValue)
    local concentrationleft = math.max(0, concentrationValue - self:GetCurrentAmount())

    return concentrationleft * (self.rechargingDurationMS / 1000)
end

---@return number time in seconds with ms precision
function Craftwright.ConcentrationData:GetTimeUntilMax()
    if self.maxQuantity == 0 then
        return 0
    end

    return self:GetTimeUntil(self.maxQuantity)
end

---@param concentrationValue number
---@return string formattedTimer
---@return boolean ready
function Craftwright.ConcentrationData:GetFormattedTimerUntil(concentrationValue)
    if self:GetCurrentAmount() >= concentrationValue then
        return '00:00:00:00', true
    end

    local restTime = self:GetTimeUntil(concentrationValue)
    local restTimeDate = date('!*t', restTime)

    return string.format(
        '%02d:%02d:%02d:%02d',
        restTimeDate.day - 1,
        restTimeDate.hour,
        restTimeDate.min,
        restTimeDate.sec
    ),
        false
end

---@return string formattedTimer
---@return boolean ready
function Craftwright.ConcentrationData:GetFormattedTimerUntilMax()
    return self:GetFormattedTimerUntil(self.maxQuantity)
end

function Craftwright.ConcentrationData:GetTimestampMax()
    return GetServerTime() + self:GetTimeUntilMax()
end

function Craftwright.ConcentrationData:GetFormattedDateMax()
    local maxDate = self:GetTimestampMax()

    local date = date('*t', maxDate) -- with local time support

    return string.format('%02d.%02d %02d:%02d', date.day, date.month, date.hour, date.min),
        not self:OnCooldown()
end

function Craftwright.ConcentrationData:OnCooldown()
    return self:GetCurrentAmount() < self.maxQuantity
end

---@class Craftwright.ConcentrationData.Serialized
---@field currencyID number
---@field lastUpdated number
---@field maxQuantity number
---@field amount number
---@field rechargeTimePerPoint number

function Craftwright.ConcentrationData:Serialize()
    ---@type Craftwright.ConcentrationData.Serialized
    local serialized = {
        currencyID = self.currencyID,
        lastUpdated = self.lastUpdated,
        amount = self.amount,
        maxQuantity = self.maxQuantity,
        rechargeTimePerPoint = self.rechargingDurationMS,
    }
    return serialized
end

---@param serialized Craftwright.ConcentrationData.Serialized
---@return Craftwright.ConcentrationData
function Craftwright.ConcentrationData:Deserialize(serialized)
    local concentrationData = Craftwright.ConcentrationData(serialized.currencyID)
    concentrationData.lastUpdated = serialized.lastUpdated
    concentrationData.maxQuantity = serialized.maxQuantity
    concentrationData.amount = serialized.amount
    concentrationData.rechargingDurationMS = serialized.rechargeTimePerPoint
    return concentrationData
end
