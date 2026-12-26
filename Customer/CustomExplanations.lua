local Craftwright = select(2, ...)

local LID = Craftwright.CONST.TEXT;
local function L(id)
    return Craftwright.LOCAL:GetText(id);
end

Craftwright_CustomExplanationsButtonMixin = {}

function Craftwright_CustomExplanationsButtonMixin:OnLoad()
    self:SetText(L("Custom Explanations"))
    self:FitToText();
end

local function OnCreate()
    local explanations = Craftwright.DB.settings.explanations;

    local Validator = function(index, label)
        if label == 'rev' then
            return { error = "'rev' is a reserved label" };
        end
        if explanations and explanations[label] then
            return { error = L(LID.EXPLANATION_DUPLICATE_LABEL) };
        end
    end

    local OnAccept = function(label, text)
        explanations[label] = text;
        CraftwrightComm:ShareCustomExplanations(explanations);
    end

    local elements = {
        {
            type = Craftwright.Dialog.Element.Text,
            text = L(LID.EXPLANATION_LABEL_DESC),
        },
        {
            type = Craftwright.Dialog.Element.EditBox,
            Validator = Validator,
        },
        {
            type = Craftwright.Dialog.Element.Text,
            text = L(LID.EXPLANATION_TEXT_DESC),
        },
        {
            type = Craftwright.Dialog.Element.EditBox,
            multiline = true,
        },
    }
    Craftwright.Dialog.Show({
        key = "custom_explanations",
        title = L("Create an Explanation"),
        submit = L("Save"),
        OnAccept = OnAccept,
        elements = elements,
        width = 450,
    })
end

local function OnModify(label, text)
    local explanations = Craftwright.DB.settings.explanations;

    local Validator = function(index, newLabel)
        if label ~= newLabel and explanations and explanations[newLabel] then
            return { error = L(LID.EXPLANATION_DUPLICATE_LABEL) };
        end
    end

    local OnAccept = function(newLabel, text)
        if newLabel ~= label then
            explanations[label] = nil;
        end
        explanations[newLabel] = text;
        CraftwrightComm:ShareCustomExplanations(explanations);
    end

    local elements = {
        {
            type = Craftwright.Dialog.Element.Text,
            text = L(LID.EXPLANATION_LABEL_DESC),
        },
        {
            type = Craftwright.Dialog.Element.EditBox,
            Validator = Validator,
            initial_text = label,
            default_text = label,
            default_label = L("Reset"),
        },
        {
            type = Craftwright.Dialog.Element.Text,
            text = L(LID.EXPLANATION_TEXT_DESC),
        },
        {
            type = Craftwright.Dialog.Element.EditBox,
            initial_text = text,
            default_text = text,
            default_label = L("Reset"),
            multiline = true,
        },
    }
    Craftwright.Dialog.Show({
        key = "custom_explanations",
        title = L("Create an Explanation"),
        submit = L("Save"),
        OnAccept = OnAccept,
        elements = elements,
        width = 450,
    })
end

local function OnDelete(label)
    local explanations = Craftwright.DB.settings.explanations;
    explanations[label] = nil;
    CraftwrightComm:ShareCustomExplanations(explanations);
end

function Craftwright_CustomExplanationsButtonMixin:Init()
    if not Craftwright.DB.settings.explanations then
        Craftwright.DB.settings.explanations = {};
    end

    -- Sort the explanations so we aren't getting random dictionary order.
    local CreateUIExplanations = function()
        local explanations = {};

        for label, text in pairs(Craftwright.DB.settings.explanations) do
            if label ~= 'rev' then
                table.insert(explanations, { label = label, text = text });
            end
        end
        table.sort(explanations, function(a, b) return a.label < b.label; end)

        return explanations;
    end

    -- The drop down button used to configure explanations
    self:SetupMenu(function(owner, rootDescription)
        local explanations = CreateUIExplanations();
        for _, entry in ipairs(explanations) do
            local label = entry.label;
            local text = entry.text;
            local subMenu = rootDescription:CreateButton(label);
            subMenu:SetTooltip(function(tooltip, elementDescription)
                GameTooltip_AddNormalLine(tooltip, Craftwright.MakeTextWhite(text));
            end);
            subMenu:CreateButton(L("Modify"), function() OnModify(label, text) end);
            subMenu:CreateButton(L("Delete"), function() OnDelete(label) end);
        end

        rootDescription:CreateButton(L("Create"), OnCreate);
    end)

    -- Inject our buttons on the right click of a name in chat.
    Menu.ModifyMenu("MENU_UNIT_FRIEND", function(owner, rootDescription, contextData)
        local collapsed = Craftwright.DB.settings.collapse_chat_context
        local prefix = collapsed and "" or L("Craftwright") .. " - "
        local subMenu = collapsed and rootDescription:CreateButton(L("Craftwright")) or rootDescription

        if collapsed then
            subMenu:CreateTitle(L("Craftwright"))
        end

        do
            subMenu:CreateDivider();
            local title = subMenu:CreateTitle(prefix .. L(LID.MANUAL_MATCHING_TITLE));
            title:SetTooltip(function(tooltip, elementDescription)
                GameTooltip_AddNormalLine(tooltip, Craftwright.MakeTextWhite(L(LID.MANUAL_MATCHING_DESC)));
            end);
        end

        local crafterRows = Craftwright.GetSortedCrafters();
        for _, crafterInfo in ipairs(crafterRows) do
            local char = crafterInfo.name;
            local charConfig = Craftwright.DB.characters[char];
            local ppID = crafterInfo.parentProfessionID;
            local ppConfig = charConfig.parent_professions[ppID];

            if ppConfig.scanning_enabled and not ppConfig.character_disabled then
                local profName = Craftwright.Utils.ProfessionNameByID(ppID);
                subMenu:CreateButton(
                    string.format(L(LID.MANUAL_MATCH), Craftwright.ColorizeCrafterName(char),
                        Craftwright.Utils.ColorizeProfessionName(ppID, profName)),
                    function()
                        -- Force the message through as if it were a match for the specified profession.
                        local customer = contextData.chatTarget;
                        local message = C_ChatInfo.GetChatLineText(contextData.lineID)
                        local customerGuid = C_ChatInfo.GetChatLineSenderGUID(contextData.lineID)
                        Craftwright.OnMessage(nil, message, customer, customerGuid, {
                            forceCrafterInfo = {
                                crafter = char,
                                parentProfID = ppID,
                            }
                        });
                    end);
            end
        end

        if next(Craftwright.DB.settings.explanations) then
            subMenu:CreateDivider();
            subMenu:CreateTitle(prefix .. L("Custom Explanations"));
            local explanations = CreateUIExplanations();
            for _, entry in ipairs(explanations) do
                local label = entry.label;
                local text = entry.text;
                local button = subMenu:CreateButton(label, function()
                    local message = Craftwright.Utils.SplitResponse(text);
                    Craftwright.Utils.SendResponses(message, contextData.chatTarget)
                end);

                button:SetTooltip(function(tooltip, elementDescription)
                    GameTooltip_AddNormalLine(tooltip, Craftwright.MakeTextWhite(text));
                end);
            end
        end

        do
            subMenu:CreateDivider()
            local target = contextData.chatTarget;
            local ignored = Craftwright.DB.settings.ignored and Craftwright.DB.settings.ignored[target];
            local title = subMenu:CreateButton(prefix .. L(ignored and LID.UNIGNORE or LID.IGNORE),
                function()
                    if ignored then
                        Craftwright.DB.settings.ignored[target] = nil
                    else
                        Craftwright.Utils.saved(Craftwright.DB.settings, 'ignored', {})[target] = 1
                    end
                end);
            title:SetTooltip(function(tooltip, elementDescription)
                GameTooltip_AddNormalLine(tooltip,
                    Craftwright.MakeTextWhite(L(ignored and LID.UNIGNORE_TOOLTIP or LID.IGNORE_TOOLTIP)));
            end);
        end
    end);

    -- The crafting order result already has Blizzard's whisper menu next to the
    -- customer's name. Add the configured explanations there so they can be
    -- sent without leaving the completed order.
    Menu.ModifyMenu("MENU_PROFESSIONS_CRAFTER_ORDER_VIEW", function(owner, rootDescription)
        local orderView = owner:GetParent() and owner:GetParent():GetParent();
        local order = orderView and orderView.order;
        if not order or not order.customerName then
            return;
        end

        local whisperStatus = orderView:GetWhisperCustomerStatus();
        local canWhisper = whisperStatus == Enum.ChatWhisperTargetStatus.CanWhisper
            or whisperStatus == Enum.ChatWhisperTargetStatus.CanWhisperGuild;
        if not canWhisper or not next(Craftwright.DB.settings.explanations) then
            return;
        end

        rootDescription:CreateDivider();
        rootDescription:CreateTitle(L("Craftwright") .. " - " .. L("Custom Explanations"));
        for _, entry in ipairs(CreateUIExplanations()) do
            local label = entry.label;
            local text = entry.text;
            local button = rootDescription:CreateButton(label, function()
                Craftwright.Utils.SendResponses(Craftwright.Utils.SplitResponse(text), order.customerName);
            end);

            button:SetTooltip(function(tooltip, elementDescription)
                GameTooltip_AddNormalLine(tooltip, Craftwright.MakeTextWhite(text));
            end);
        end
    end);
end
