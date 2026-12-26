-- The pages of the Config window that apply to every crafter: what a message has to
-- say to be read at all, and the replies.
local Craftwright = select(2, ...)

local LID = Craftwright.CONST.TEXT
local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

local function AddPage(key, template)
    local page = nil
    Craftwright.Config.pages[key] = function()
        if not page then
            page = CreateFrame('Frame', nil, CraftwrightConfigPage.Options, template)
        end
        page:Init()
        return page
    end
end

-------------------------------------------------------------------------------
-- Chat keywords
-------------------------------------------------------------------------------

CraftwrightChatKeywordsMixin = {}

function CraftwrightChatKeywordsMixin:Init()
    self.tabGroup = CreateTabGroup()
    self.Header.Title:SetText(L('config.chat_keywords'))
    self.Header.Summary:SetText(L('config.chat_keywords.summary'))
    Craftwright.SetupTextInput(self, self.Inclusions, 'inclusions')
    Craftwright.SetupTextInput(self, self.Exclusions, 'exclusions')
end

function CraftwrightChatKeywordsMixin:GetConfigValue(keyword)
    return Craftwright.DB.settings[keyword]
end

function CraftwrightChatKeywordsMixin:UpdateConfigValue(keyword, value)
    Craftwright.DB.settings[keyword] = value
end

function CraftwrightChatKeywordsMixin:OnConfigChange()
    Craftwright.Config.OnConfigChange()
end

AddPage('keywords', 'CraftwrightChatKeywordsTemplate')

-------------------------------------------------------------------------------
-- Replies
-------------------------------------------------------------------------------

CraftwrightGreetingConfigPanelMixin = {}

local COMMON = {
    'GREETING_I_CAN_CRAFT_ITEM',
    'GREETING_ALT_CAN_CRAFT_ITEM',
    'GREETING_I_HAVE_PROF',
    'GREETING_ALT_SUFFIX',
    'GREETING_TIP',
}
local RARE = { 'GREETING_ALT_HAS_PROF', 'GREETING_BUSY' }

function CraftwrightGreetingConfigPanelMixin:Init()
    self.tabGroup = CreateTabGroup()
    self.Header.Title:SetText(L('config.replies'))
    self.Header.Summary:SetText(L('config.replies.summary'))
    self.greetings = {
        ['GREETING_I_CAN_CRAFT_ITEM'] = { placeholders = { '{crafter}', '{item}' } },
        ['GREETING_I_HAVE_PROF'] = {
            placeholders = { '{crafter}', '{profession}', '{profession_link}' },
        },
        ['GREETING_ALT_CAN_CRAFT_ITEM'] = { placeholders = { '{crafter}', '{item}' } },
        ['GREETING_ALT_HAS_PROF'] = { placeholders = { '{crafter}', '{profession}' } },
        ['GREETING_ALT_SUFFIX'] = { placeholders = { '{crafter}' } },
        ['GREETING_BUSY'] = { placeholders = {} },
        ['GREETING_TIP'] = { placeholders = {} },
    }

    for _, key in ipairs(COMMON) do
        Craftwright.SetupTextInput(self, self[key], key)
    end
    for _, key in ipairs(RARE) do
        Craftwright.SetupTextInput(self, self[key], key)
        self[key]:SetShown(self.more or false)
    end
    self.TagsButton:SetText(L('dialog.tag.header'))
    self.TagsButton:FitToText()
    self.TagsButton:SetShown(self.more or false)
    self.MoreButton.Text:SetText(
        L(self.more and 'config.less_options' or 'config.more_options')
    )
end

function CraftwrightGreetingConfigPanelMixin:OnMoreClick()
    Craftwright.Config.CommitEdits()
    self.more = not self.more
    self:Init()
end

AddPage('replies', 'CraftwrightRepliesTemplate')

function CraftwrightGreetingConfigPanelMixin:GetConfigValue(keyword)
    local sv = Craftwright.DB.settings.greeting or {}
    return sv[keyword] or L(LID[keyword])
end

function CraftwrightGreetingConfigPanelMixin:UpdateConfigValue(keyword, value)
    local sv = Craftwright.Utils.saved(Craftwright.DB.settings, 'greeting', {})
    if value == '' then
        sv[keyword] = nil
    else
        sv[keyword] = value
    end
    CraftwrightComm:ShareCustomGreeting(sv)
end

function CraftwrightGreetingConfigPanelMixin:OnConfigChange() end

function CraftwrightGreetingConfigPanelMixin:GetDisplayValue(keyword)
    return Craftwright.Config.SubstituteTags(self:GetConfigValue(keyword))
end

function CraftwrightGreetingConfigPanelMixin:IncludeContextInAutoComplete(keyword)
    return true
end

function CraftwrightGreetingConfigPanelMixin:Validate(keyword, user_value, reporter)
    local value = Craftwright.Config.SubstituteTags(user_value)

    local extra_placeholders = {}
    local num_extra_placeholders = 0
    local placeholders = self.greetings[keyword].placeholders
    for placeholder in string.gmatch(value, '%b{}') do
        if not Craftwright.Utils.Contains(placeholders, placeholder) then
            table.insert(extra_placeholders, placeholder)
            num_extra_placeholders = num_extra_placeholders + 1
        end
    end
    local missing_placeholders = {}
    local num_missing_placeholders = 0
    for i, placeholder in ipairs(placeholders) do
        if not value:match(placeholder) then
            table.insert(missing_placeholders, placeholder)
            num_missing_placeholders = num_missing_placeholders + 1
        end
    end

    local messages = {}
    if num_extra_placeholders > 0 then
        table.insert(
            messages,
            string.format(L(LID.EXTRA_PLACEHOLDERS), table.concat(extra_placeholders, ', '))
        )
    end
    if value:match('%%s') then
        table.insert(messages, L(LID.LEGACY_PLACEHOLDERS))
    end
    if num_missing_placeholders > 0 then
        table.insert(
            messages,
            string.format(L(LID.MISSING_PLACEHOLDERS), table.concat(missing_placeholders, ', '))
        )
    end
    local message = table.concat(messages, '\n\n')
    if num_extra_placeholders > 0 then
        reporter:Error(message)
    elseif message ~= '' then
        reporter:Warning(function(tooltip)
            tooltip:SetText(message, 1, 1, 1, 1, true)
            Craftwright.Config.AppendSubstitutionTagTooltip(user_value, tooltip, false)
        end)
    else
        Craftwright.Config.PopulateSubstitutionTagTooltip(user_value, reporter)
    end
end
