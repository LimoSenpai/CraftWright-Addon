local Craftwright = select(2, ...)

local LID = Craftwright.CONST.TEXT
local function L(id)
    return Craftwright.LOCAL:GetText(id)
end

local saved = Craftwright.Utils.saved

local LibSerialize = LibStub('LibSerialize')
local LibDeflate = LibStub('LibDeflate')

-- We don't use this yet, but if we ever want a manual import/export process, use these:
--[[
function Craftwright.Utils:Export(data)
    local serialized = LibSerialize:Serialize(data)
    local compressed = LibDeflate:CompressDeflate(serialized)
    local encoded = LibDeflate:EncodeForPrint(compressed);
    return encoded;
end

function Craftwright.Utils:Import(encoded)
    local decoded = LibDeflate:DecodeForPrint(encoded);
    if not decoded then return end
    local decompressed = LibDeflate:DecompressDeflate(decoded)
    if not decompressed then return end
    local success, data = LibSerialize:Deserialize(decompressed)
    if not success then return end
    return data;
end
]]

CraftwrightComm = LibStub('AceAddon-3.0'):NewAddon('Craftwright', 'AceComm-3.0')
local LibSerialize = LibStub('LibSerialize')
local LibDeflate = LibStub('LibDeflate')

local CRAFTWRIGHT_COMM_PREFIX = 'CRAFTWRIGHT'
function CraftwrightComm:OnEnable()
    self:RegisterComm(CRAFTWRIGHT_COMM_PREFIX)
end

CraftwrightComm.Operations = {
    ShareCharacterData = 'share_char_data',
    Handshake = 'handshake',
    ShareCustomerOrder = 'share_customer_order',
    ShareCustomGreeting = 'share_custom_greeting',
    ShareCustomExplanations = 'share_custom_explanations',
    ShareAnalytics = 'share_analytics',
    Ping = 'ping',
}

CraftwrightComm.Permissions = {
    Full = 1,
    Analytics = 2,
}

CraftwrightComm.PermissionStrings = {
    [CraftwrightComm.Permissions.Full] = {
        name = LID.LINKED_ACCOUNT_PERMISSION_FULL,
        desc = LID.ACCOUNT_LINK_FULL_CONTROL_DESC,
    },
    [CraftwrightComm.Permissions.Analytics] = {
        name = LID.LINKED_ACCOUNT_PERMISSION_ANALYTICS,
        desc = LID.ACCOUNT_LINK_ANALYTICS_DESC,
    },
}

-- A flag to send the request to all known linked accounts
local TARGET_ALL = nil

-- Accounts that respond to the initial sharing phase are stored here. From then
-- on, we keep this updated with who is talking to us, and we only talk back to
-- them. If a new remote account comes online, their sharing phase will replace
-- any prior entry from that account.
local remoteTargets = nil

local function HaveTarget()
    if remoteTargets then
        for _, target in pairs(remoteTargets) do
            if next(target) then
                return true
            end
        end
    end

    -- We either have no one to talk to, or we haven't sent our greeting yet.
    -- The greeting syncs in both directions, so it's fine to skip updates
    -- before then. It's likely impossible in practice to sneak something into
    -- this window.
    return false
end

local function LinkedAccountsConfigured()
    if not Craftwright.DB.realm.linked_accounts or not next(Craftwright.DB.realm.linked_accounts) then
        return false
    end
    return true
end

local function CreateInitialTargets()
    local targets = {}

    for char, charConfig in pairs(Craftwright.DB.characters) do
        if charConfig.sourceID ~= nil and charConfig.sourceID ~= Craftwright.DB.settings.my_uuid then
            targets[charConfig.sourceID] = targets[charConfig.sourceID] or {}
            targets[charConfig.sourceID][char] = true
        end
    end

    for sourceID, info in pairs(Craftwright.DB.realm.linked_accounts) do
        if Craftwright.Utils.Contains(info.permissions, CraftwrightComm.Permissions.Full) then
            targets[sourceID] = targets[sourceID] or {}
            for _, char in ipairs(info.backup_chars) do
                targets[sourceID][char] = true
            end
        end
    end

    return targets
end

-- Sharing has 3 phases. The first side sends an InitialInquiry with their
-- current profession revisions. The other side immediately responds with a
-- ResponseInquiry with its revisions. (We could potentially be smarter here
-- since we have a view of the other side already, but this data is small and
-- this keeps it clean and easy.) The side that received the InitialInquiry then
-- falls through and starts is ResponseData phase. When the originating side
-- receives the ResponseInquiry, it moves directly to the ResponseData phase
-- (without infinitely recursing on more ResponseInquiries). By the end, both
-- sides will have received any out of date profession information that the
-- other side has.
--
-- We do this full flow when establishing a linked account and when a character
-- logs in to catch up on any changes it missed while offline. This message is
-- also the only one we allow through while 'remoteTargets' is not initialized.
-- This initial sharing phase is also used to seed the remoteTargets so we know
-- who is online for future messages.
--
-- When individual profession changes are made, they are pushed across directly
-- with the ResponseData phase since we know the other side is out of date.
local SharingState = {
    InitialInquiry = 1,
    ResponseInquiry = 2,
    ResponseData = 3,
}

-- Filter our character list to only the revisions to send a small amount of
-- data in our greeting to other accounts.
local function CreateRevisions()
    local revisions = {}
    for char, charConfig in pairs(Craftwright.DB.characters) do
        for ppID, ppConfig in pairs(charConfig.parent_professions) do
            local ppRev = saved(revisions, char, {})
            ppRev[ppID] = ppConfig.rev or 0
        end
    end
    return revisions
end

-- Linked accounts can update eachother about a 3rd account, but only if the 3rd
-- account is also a linked such that the receiver can see it directly.
-- Inquiries include the requester's peer list so the response can be filtered.
local function MyPeers()
    local peers = {}
    for peer, _ in pairs(Craftwright.DB.realm.linked_accounts) do
        table.insert(peers, peer)
    end
    return peers
end

local function CharacterInPeers(charConfig, peers)
    for _, peer in ipairs(peers) do
        if charConfig.sourceID == peer then
            return true
        end
    end

    return false
end

local function GreetingRevision()
    local greeting = Craftwright.DB.settings.greeting
    return greeting and greeting.rev or 0
end

local function ExplanationsRevision()
    local explanations = Craftwright.DB.settings.explanations
    return explanations and explanations.rev or 0
end

local function SendShareCharacterData(target, data)
    CraftwrightComm:Transmit(data, CraftwrightComm.Operations.ShareCharacterData, target)
end

local function SendResponseCharacterData(target, characters, greeting, explanations)
    SendShareCharacterData(target, {
        characters = characters,
        greeting = greeting,
        explanations = explanations,
        state = SharingState.ResponseData,
    })
end

local function ShareCharacterData_(state, target)
    if not LinkedAccountsConfigured() then
        return
    end

    local revisions = CreateRevisions()
    local peers = MyPeers()
    local data = {
        revisions = revisions,
        peers = peers,
        greeting_revision = GreetingRevision(),
        explanations_revision = ExplanationsRevision(),
        state = state,
    }
    SendShareCharacterData(target, data)
end

local function ReceiveShareCustomGreeting_(greeting)
    if
        not Craftwright.DB.settings.greeting
        or ((Craftwright.DB.settings.greeting.rev or 0) < greeting.rev)
    then
        Craftwright.DB.settings.greeting = greeting
    end
end

local function ReceiveShareCustomExplanations_(explanations)
    if
        not Craftwright.DB.settings.explanations
        or ((Craftwright.DB.settings.explanations.rev or 0) < explanations.rev)
    then
        Craftwright.DB.settings.explanations = explanations
    end
end

local function ReceiveShareCharacterData(sender, data, senderID)
    if data.state == SharingState.InitialInquiry then
        -- The other side is requesting data, so we do the same to make sure
        -- everything is in sync.
        ShareCharacterData_(SharingState.ResponseInquiry, sender)
    end

    local characters = data.characters
    if characters then
        -- Process a reply with more up to date profession information. We verify
        -- one last time here that we only import more recent data.
        for char, charConfig in pairs(characters) do
            local localCharConfig = Craftwright.DB.characters[char]

            if not localCharConfig and string.find(char, "'") then
                -- See issue #48.
                -- We had incorrect realm shortening at one point that removed
                -- single quotes when it should not have. If we have received a
                -- correctly shortened realm, check if we have the
                -- corresponding entry with the incorrectly shortened name and
                -- swap them before continuing.
                local brokenChar = char:gsub("[']", '')
                localCharConfig = Craftwright.DB.characters[brokenChar]
                if localCharConfig then
                    Craftwright.DB.characters[char] = localCharConfig
                    Craftwright.DB.characters[brokenChar] = nil
                end
            end

            if not localCharConfig then
                Craftwright.DB.characters[char] = charConfig
            else
                if not localCharConfig.sourceID then
                    localCharConfig.sourceID = charConfig.sourceID
                end
                for ppID, ppConfig in pairs(charConfig.parent_professions) do
                    if
                        not localCharConfig.parent_professions[ppID]
                        or ((localCharConfig.parent_professions[ppID].rev or 0) < (ppConfig.rev or 0))
                        or ppConfig.character_disabled
                    then
                        localCharConfig.parent_professions[ppID] = ppConfig
                        if ppConfig.character_disabled then
                            -- The other side can't send the lack of something
                            -- without a special payload, so we handle the
                            -- character_disabled flag specially to copy the
                            -- parent side behavior of wiping out child
                            -- professions.
                            Craftwright.RemoveChildProfessions(localCharConfig, parentProfID)
                        elseif charConfig.professions then -- Can be excluded for parent only changes
                            for id, config in pairs(charConfig.professions) do
                                if config.parentProfID == ppID then
                                    localCharConfig.professions[id] = config
                                end
                            end
                        end
                    end
                end
            end
        end
        if next(characters) then
            CraftwrightComm.applying_remote_state = true
            Craftwright.OnCrafterListModified()
            CraftwrightComm.applying_remote_state = false
        end
    end

    if data.greeting then
        ReceiveShareCustomGreeting_(data.greeting)
    end

    if data.explanations then
        ReceiveShareCustomExplanations_(data.explanations)
    end

    if data.state ~= SharingState.ResponseData then
        -- We were given revisions. Respond with any character data that is
        -- either newer than or not included in the revisions, filtered by what
        -- the peer told us they are allowed to see.
        local revisions = data.revisions

        local brokenRevisions = {}
        for char, _ in pairs(revisions) do
            -- See issue #48.
            -- We might receive revisions where a shortened realm name has
            -- already been corrected on the this side. If we simply roll with
            -- that, we'll send them the bad version back. Convert all correct
            -- realm names to bad realm names so we can see if we have any
            -- locally and delete them. (We can only convert from good to bad,
            -- not from bad to good)
            if string.find(char, "'") then
                brokenRevisions[char:gsub("[']", '')] = true
            end
        end

        local responseCharacters = {}
        local peers = data.peers
        for char, localCharConfig in pairs(Craftwright.DB.characters) do
            local characterOwnedByPeer = localCharConfig.sourceID == senderID
            if CharacterInPeers(localCharConfig, peers) or characterOwnedByPeer then
                local remoteCharConfig = revisions[char]
                if not remoteCharConfig then
                    if brokenRevisions[char] then
                        Craftwright.DB.characters[char] = nil
                    else
                        if next(localCharConfig.parent_professions) then
                            responseCharacters[char] = localCharConfig
                        end
                    end
                else
                    -- Both sides have the character, walk the professions and
                    -- return only what the other side has out of date.
                    for ppID, ppConfig in pairs(localCharConfig.parent_professions) do
                        if
                            not remoteCharConfig[ppID]
                            or ((remoteCharConfig[ppID] or 0) < (ppConfig.rev or 0))
                        then
                            local rc = saved(responseCharacters, char, {})
                            local pps = saved(rc, 'parent_professions', {})
                            pps[ppID] = ppConfig

                            -- Only the character owning account has access to
                            -- modify professions, so we don't need to worry
                            -- about sending them.
                            --
                            -- Note that this can lead to errors if the user
                            -- manually does CLEANUP on the owning account but
                            -- not on the other account.
                            if not characterOwnedByPeer then
                                for id, config in pairs(localCharConfig.professions) do
                                    if config.parentProfID == ppID then
                                        local profs = saved(rc, 'professions', {})
                                        profs[id] = config
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        local greetingResponse = nil
        local greetingRevision = GreetingRevision()
        if data.greeting_revision and data.greeting_revision < greetingRevision then
            greetingResponse = Craftwright.DB.settings.greeting
        end

        local explanationsResponse = nil
        local explanationsRevision = ExplanationsRevision()
        if data.explanations_revision and data.explanations_revision < explanationsRevision then
            explanationsResponse = Craftwright.DB.settings.explanations
        end

        if next(responseCharacters) or greetingResponse or explanationsResponse then
            SendResponseCharacterData(
                sender,
                responseCharacters,
                greetingResponse,
                explanationsResponse
            )
        end
    end
end

function CraftwrightComm:ShareCharacterData()
    ShareCharacterData_(SharingState.InitialInquiry)
end

local function AddOnePpMsg(msgCharacters, char, charConfig, ppID, ppConfig, ppChangeOnly)
    local mc = saved(msgCharacters, char, {})
    mc.sourceID = charConfig.sourceID

    local pps = saved(mc, 'parent_professions', {})
    pps[ppID] = ppConfig

    if not ppChangeOnly then
        for id, config in pairs(charConfig.professions) do
            if config.parentProfID == ppID then
                local profs = saved(mc, 'professions', {})
                profs[id] = config
            end
        end
    end
end

-- For the toggle-all buttons at the top of the character list, do a bulk push
-- of all parent professions with no child profession data.
function CraftwrightComm:ShareAllPpCharacterModifications()
    if not LinkedAccountsConfigured() then
        return
    end

    for _, charConfig in pairs(Craftwright.DB.characters) do
        for _, ppConfig in pairs(charConfig.parent_professions) do
            ppConfig.rev = (ppConfig.rev or 0) + 1
        end
    end

    if not HaveTarget() then
        return
    end

    local msgCharacters = {}
    local ppChangeOnly = true
    for char, charConfig in pairs(Craftwright.DB.characters) do
        for ppID, ppConfig in pairs(charConfig.parent_professions) do
            AddOnePpMsg(msgCharacters, char, charConfig, ppID, ppConfig, ppChangeOnly)
        end
    end

    SendResponseCharacterData(TARGET_ALL, msgCharacters)
end

-- A single modification to the profession. We don't get specific - if they
-- changed anything, toss the whole profession across.
function CraftwrightComm:ShareCharacterModification(char, ppID, ppChangeOnly)
    if not LinkedAccountsConfigured() then
        return
    end

    local charConfig = Craftwright.DB.characters[char]
    local ppConfig = charConfig.parent_professions[ppID]
    ppConfig.rev = (ppConfig.rev or 0) + 1

    if not HaveTarget() then
        return
    end

    local msgCharacters = {}

    AddOnePpMsg(msgCharacters, char, charConfig, ppID, ppConfig, ppChangeOnly)

    SendResponseCharacterData(TARGET_ALL, msgCharacters)
end

Craftwright.Events:Register('CHARACTER_ENABLED', function(ctxt)
    CraftwrightComm:ShareCharacterModification(ctxt.name, ctxt.ppInfo.professionID)
end)

function CraftwrightComm:ShareCustomerOrder(message, customer, customerGuid, lastChatFrameMessage)
    if not HaveTarget() or not LinkedAccountsConfigured() then
        return
    end
    if CraftwrightComm.applying_remote_state then
        return
    end -- Block infinite recursion
    if not Craftwright.DB.settings.proxy_send_enabled then
        return
    end -- We're disabled

    local data = {
        message = message,
        customer = customer,
        customerGuid = customerGuid,
        lastChatFrameMessage = Craftwright.Utils.DeepCopy(lastChatFrameMessage),
    }

    -- Trying to send a function crashes serialization. Only seen this in testing at args[9]
    if
        data.lastChatFrameMessage
        and data.lastChatFrameMessage.args
        and type(data.lastChatFrameMessage.args[9]) == 'function'
    then
        data.lastChatFrameMessage.args[9] = nil
        data.lastChatFrameMessage.args['n'] = data.lastChatFrameMessage.args['n'] - 1
    end

    CraftwrightComm:Transmit(data, CraftwrightComm.Operations.ShareCustomerOrder, TARGET_ALL)
end

local function ReceiveShareCustomerOrder(sender, data, senderID)
    if not Craftwright.DB.settings.proxy_receive_enabled then
        return
    end
    if
        not Craftwright.InjectLastChatFrameMessage(
            data.customer,
            data.message,
            data.lastChatFrameMessage
        )
    then
        return
    end

    -- We pull the formatted message from a rotating chat log buffer, so
    -- inject the raw chat frame into that so it can be found.
    CraftwrightComm.applying_remote_state = true

    -- Make sure the button is showing so the banner can be shown.
    CraftwrightScannerMenu:ShowForProxyOrder()

    -- The sending side only sends after they get a match, but the minimum
    -- amount of data to send is simply the message itself and the customer. We
    -- have all the same config on this side, so we can process it in the same
    -- way. This is more work on this side, but it minimizes both the sent data and
    -- the differences between a received message and a naturally detected message.
    Craftwright.OnMessage('CHAT_MSG_CHANNEL', data.message, data.customer, data.customerGuid)

    CraftwrightComm.applying_remote_state = false
end

function CraftwrightComm:ShareCustomGreeting(greeting)
    if not LinkedAccountsConfigured() then
        return
    end

    greeting.rev = (greeting.rev or 0) + 1

    if not HaveTarget() then
        return
    end
    if CraftwrightComm.applying_remote_state then
        return
    end -- Block infinite recursion

    CraftwrightComm:Transmit(greeting, CraftwrightComm.Operations.ShareCustomGreeting, TARGET_ALL)
end

local function ReceiveShareCustomGreeting(sender, data, senderID)
    ReceiveShareCustomGreeting_(data)
end

function CraftwrightComm:ShareCustomExplanations(explanations)
    if not LinkedAccountsConfigured() then
        return
    end

    explanations.rev = (explanations.rev or 0) + 1

    if not HaveTarget() then
        return
    end
    if CraftwrightComm.applying_remote_state then
        return
    end -- Block infinite recursion

    CraftwrightComm:Transmit(
        explanations,
        CraftwrightComm.Operations.ShareCustomExplanations,
        TARGET_ALL
    )
end

local function ReceiveShareCustomExplanations(sender, data, senderID)
    ReceiveShareCustomExplanations_(data)
end

local todosByAccount = {}
local function SendPing(targetAccountID, todo)
    -- This is a lightweight check to see who on the other account is online
    -- before we do a more heavy weight send. We don't want to try to send a
    -- huge payload to a bunch of characters to find out none of them are
    -- online.
    local account = Craftwright.DB.realm.linked_accounts[targetAccountID]
    if not account then
        return
    end

    local targets = { [targetAccountID] = {} }
    for _, char in ipairs(account.backup_chars) do
        targets[targetAccountID][char] = true
    end

    local todos = saved(todosByAccount, targetAccountID, {})
    table.insert(todos, todo)

    CraftwrightComm:Transmit(
        { state = SharingState.InitialInquiry },
        CraftwrightComm.Operations.Ping,
        targets
    )
end

local function ReceivePing(sender, data, senderID)
    if data.state == SharingState.InitialInquiry then
        CraftwrightComm:Transmit(
            { state = SharingState.ResponseInquiry },
            CraftwrightComm.Operations.Ping,
            sender
        )
    else
        local todos = todosByAccount[senderID]
        for _, todo in ipairs(todos) do
            todo(senderID, sender)
        end
        todosByAccount[senderID] = nil
    end
end

local function ShareAnalytics_(senderID, sender, state, sinceLastUpdate)
    local analytics = Craftwright.DB.analytics
    local lastShare = Craftwright.DB.realm.linked_accounts[senderID].last_analytics_share

    Craftwright.Utils.printTable(
        'ShareAnalytics_ Account',
        Craftwright.DB.realm.linked_accounts[senderID]
    )

    if sinceLastUpdate and lastShare then
        -- Copy the analytics table, then filter the 'times' lists to be more
        -- recent than the last sharing time.
        local allAnalytics = analytics
        analytics = { seen_items = {} }
        local dst = analytics.seen_items
        local src = allAnalytics.seen_items
        if src then
            for itemID, srcEntry in pairs(src) do
                local times = {}
                for _, t in ipairs(srcEntry.times) do
                    if Craftwright.Analytics.GetTimeStamp(t) > lastShare then
                        table.insert(times, t)
                    end
                end
                if #times ~= 0 then
                    dst[itemID] = {}
                    dstEntry = dst[itemID]
                    for key, value in pairs(srcEntry) do
                        if key ~= 'times' then
                            dstEntry[key] = value
                        end
                    end
                    dst[itemID].times = times
                end
            end
        end
    end

    CraftwrightComm:Transmit(
        { analytics = analytics, state = state, recent = sinceLastUpdate },
        CraftwrightComm.Operations.ShareAnalytics,
        sender
    )
end

local function MergeTimes(myTimes, otherTimes)
    local GetTime = Craftwright.Analytics.GetTimeStamp
    local i, j = 1, 1
    local merged = {}
    local merging = false
    while i <= #myTimes and j <= #otherTimes do
        local myTime = GetTime(myTimes[i])
        local otherTime = GetTime(otherTimes[j])
        if myTime == otherTime then
            local myTable = type(myTimes[i]) == 'table'
            local otherTable = type(otherTimes[j]) == 'table'
            if myTable and otherTable then
                -- If both sides saw repeats, take the max. We
                -- assume they were both watching, but one of them
                -- stayed online longer and saw more repeats.
                myTimes[i].c = math.max(myTimes[i].c or 1, otherTimes[j].c or 1)
            elseif otherTable then
                myTimes[i] = otherTimes[j]
            end

            if merging then
                table.insert(merged, myTimes[i])
            end
            i = i + 1
            j = j + 1
        elseif myTime < otherTime then
            if merging then
                table.insert(merged, myTimes[i])
            end
            i = i + 1
        else
            assert(myTime > otherTime)

            -- The other side has an entry that needs to go before our next
            -- entry, so time to copy and start merge inserting.
            if not merging then
                merging = true
                for copyI = 1, i - 1, 1 do
                    table.insert(merged, myTimes[copyI])
                end
            end

            table.insert(merged, otherTimes[j])
            j = j + 1
        end
    end

    if merging then
        while i <= #myTimes do
            table.insert(merged, myTimes[i])
            i = i + 1
        end
    end
    while j <= #otherTimes do
        if merging then
            table.insert(merged, otherTimes[j])
        else
            table.insert(myTimes, otherTimes[j])
        end
        j = j + 1
    end

    assert(merging or #merged == 0)
    return merging, merging and merged or myTimes
end

Craftwright.Utils.onLoad(function()
    if not Craftwright.Debug.IsEnabled() then
        return
    end

    function TestCase(index, myTimes, otherTimes, expectedMerged, expected)
        local merged, times = MergeTimes(myTimes, otherTimes)
        local failed = false
        if merged ~= expectedMerged then
            failed = true
        end
        if not merged and times ~= myTimes then
            failed = true
        end
        if #times ~= #expected then
            failed = true
        end
        for i, e in ipairs(expected) do
            if type(times[i]) == 'table' then
                if type(e) ~= 'table' then
                    failed = true
                end
                if times[i].t ~= e.t then
                    failed = true
                end
                if times[i].c ~= e.c then
                    failed = true
                end
            elseif times[i] ~= e then
                failed = true
            end
        end
        if failed then
            Craftwright.Utils.printTable('Failed Testcase Output', {
                index = index,
                merged = merged,
                expectedMerged = expectedMerged,
                times = times,
                expected = expected,
            })
            assert(not failed)
        end
    end

    -- Basic equal
    TestCase(1, { 1, 2, 3 }, { 1, 2, 3 }, false, { 1, 2, 3 })
    -- mine longer
    TestCase(2, { 1, 2, 3, 4 }, { 1, 2, 3 }, false, { 1, 2, 3, 4 })
    -- other longer
    TestCase(3, { 1, 2, 3 }, { 1, 2, 3, 4 }, false, { 1, 2, 3, 4 })
    -- other has a hole
    TestCase(4, { 1, 2, 3 }, { 1, 3, 4 }, false, { 1, 2, 3, 4 })
    -- Merges needed, other longer
    TestCase(5, { 1, 4 }, { 1, 2, 3 }, true, { 1, 2, 3, 4 })
    -- Merges needed, mine longer
    TestCase(6, { 11, 14, 15 }, { 11, 12, 13 }, true, { 11, 12, 13, 14, 15 })

    -- Mixed formats
    TestCase(7, { { t = 1 }, 9, 12 }, { 1, 2, { t = 5 } }, true, { { t = 1 }, 2, { t = 5 }, 9, 12 })
    TestCase(8, { { t = 1, c = 2 } }, { 1, 2 }, false, { { t = 1, c = 2 }, 2 })
    TestCase(8, { { t = 1, c = 2 } }, { { t = 1, c = 5 }, 2 }, false, { { t = 1, c = 5 }, 2 })
    TestCase(9, { 1 }, { { t = 1, c = 5 }, 2 }, false, { { t = 1, c = 5 }, 2 })
    TestCase(10, { 1, 3, 5 }, { 2, { t = 5, c = 5 } }, true, { 1, 2, 3, { t = 5, c = 5 } })
    TestCase(11, { 1, 3, { t = 5, c = 5 } }, { 2, 5 }, true, { 1, 2, 3, { t = 5, c = 5 } })
    TestCase(12, { 1, 3, { t = 5, c = 5 } }, { 2 }, true, { 1, 2, 3, { t = 5, c = 5 } })
    TestCase(12, { 1, 3 }, { 2, { t = 5, c = 5 } }, true, { 1, 2, 3, { t = 5, c = 5 } })
end)

local function ReceiveShareAnalytics(sender, data, senderID)
    if data.state == SharingState.InitialInquiry then
        ShareAnalytics_(senderID, sender, SharingState.ResponseInquiry, data.recent)
    end

    local function OnExitUpdate()
        Craftwright.DB.realm.linked_accounts[senderID].last_analytics_share = time()
        CraftwrightCraftingOrderPage:UpdateAnalytics()
    end

    -- Our share analytics implementation is a merge. Any time stamps present on
    -- both sides are left in place and treated as being the same entry. If one
    -- side has an entry the other doesn't, it is merged into the collection at
    -- the right spot. To avoid terrible performance, once we need to start
    -- merging, we copy over all recent data and start appending to a new list
    -- to replace the list rather than inserting in the middle of the list.
    local other = data.analytics.seen_items
    local mine = Craftwright.DB.analytics.seen_items
    if not mine then
        Craftwright.DB.analytics.seen_items = other
        OnExitUpdate()
        return
    end
    if not other then
        return
    end

    for itemID, otherItem in pairs(other) do
        local myItem = mine[itemID]
        if not myItem then
            mine[itemID] = otherItem
        else
            -- If one side has identified the profession, accept it if we have
            -- not yet. If there's a difference, we leave our value in place and
            -- spit out a message about it.
            if otherItem.ppID then
                if not myItem.ppID then
                    myItem.ppID = otherItem.ppID
                elseif otherItem.ppID ~= myItem.ppID then
                    item = Item:CreateFromItemID(itemID)
                    item:ContinueOnItemLoad(function()
                        local myProf = Craftwright.Utils.ColorizedProfessionNameByID(myItem.ppID)
                        local otherProf =
                            Craftwright.Utils.ColorizedProfessionNameByID(otherItem.ppID)
                        print(
                            string.format(
                                L(LID.ANALYTICS_PROF_MISMATCH),
                                item:GetItemLink(),
                                myProf,
                                otherProf
                            )
                        )
                    end)
                end
            end

            local myTimes = myItem.times
            local otherTimes = otherItem.times
            local merged, times = MergeTimes(myTimes, otherTimes)
            if merged then
                myItem.times = times
            else
                assert(myTimes == times)
            end
        end
    end

    OnExitUpdate()
end

function CraftwrightComm:ShareAnalytics(targetAccountID, sinceLastUpdate)
    SendPing(targetAccountID, function(senderID, sender)
        ShareAnalytics_(targetAccountID, sender, SharingState.InitialInquiry, sinceLastUpdate)
    end)
end

local function MakeUUID()
    local template = 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'
    return string.gsub(template, '[xy]', function(c)
        local v = (c == 'x') and random(0, 0xf) or random(8, 0xb)
        return string.format('%x', v)
    end)
end

local function InitMyUUID()
    if not Craftwright.DB.settings.my_uuid then
        local random = math.random
        local myUuid = MakeUUID()
        Craftwright.DB.settings.my_uuid = myUuid
        for char, charConfig in pairs(Craftwright.DB.characters) do
            charConfig.sourceID = myUuid
        end
    end
end

function CraftwrightComm:SendHandshake(target, nickname, permissions)
    Craftwright.pending_peer_accept = {
        character = target,
        nickname = nickname,
        permissions = permissions,
    }

    InitMyUUID()
    CraftwrightComm:Transmit({
        remoteID = Craftwright.DB.settings.my_uuid,
        version = Craftwright.CONST.COMM_VERSION,
        permissions = permissions,
    }, CraftwrightComm.Operations.Handshake, target)
end

CraftwrightComm.Result = {
    OK = 1,
    VersionMismatch = 1,
    UserDenied = 2,
}

local function GetRejectionMessage(result, data)
    if result == CraftwrightComm.Result.VersionMismatch then
        return string.format(L(LID.VERSION_MISMATCH), data, Craftwright.CONST.COMM_VERSION)
    end
    if result == CraftwrightComm.Result.UserDenied then
        return L(LID.LINKED_ACCOUNT_USER_REJECTED)
    end

    return 'Received unknown error code: ' .. result .. '. Argument: ' .. (data or 'none')
end

local function AcceptPeerRequest_(pending)
    local linkedAccounts = saved(Craftwright.DB.realm, 'linked_accounts', {})
    linkedAccounts[pending.remoteID] = {
        nickname = pending.nickname,
        backup_chars = { pending.character },
        permissions = pending.permissions,
    }

    if not remoteTargets then
        -- If this is the first time we're linking to anyone, we didn't
        -- initialize remoteTargets. We know who we're talking to already, so we
        -- can fully initialize it.
        remoteTargets = {
            [pending.remoteID] = { [pending.character] = time() },
        }
    end

    if not Craftwright.Utils.Contains(pending.permissions, CraftwrightComm.Permissions.Full) then
        -- In case we're changing permissions to not include full, wipe out any
        -- remote characters.
        for char, charConfig in pairs(Craftwright.DB.characters) do
            if charConfig.sourceID == pending.remoteID then
                Craftwright.DB.characters[char] = nil
            end
        end
        Craftwright.OnCrafterListModified()
    end

    Craftwright.Utils.printTable('linkedAccounts:', linkedAccounts)
end

local function ReceiveHandshake(sender, data)
    if data.result then
        if data.result == CraftwrightComm.Result.OK then
            Craftwright.pending_peer_accept.remoteID = data.result_data.remoteID
            AcceptPeerRequest_(Craftwright.pending_peer_accept)
            Craftwright.pending_peer_accept = nil
            Craftwright.OnPendingPeerAccepted()

            -- Now that we know about the peer, kick off the initial sharing, which is
            -- necessary to identify some characters on the other side so we can use
            -- them to stay in sync.
            ShareCharacterData_(SharingState.InitialInquiry, sender)
        else
            print(
                string.format(
                    L(LID.LINKED_ACCOUNT_REJECTED),
                    GetRejectionMessage(data.result, data.result_data)
                )
            )
        end
        return
    end

    if data.version ~= Craftwright.CONST.COMM_VERSION then
        CraftwrightComm:Transmit({
            result = CraftwrightComm.Result.VersionMismatch,
            result_data = Craftwright.CONST.COMM_VERSION,
        }, CraftwrightComm.Operations.Handshake, sender)
        return
    end

    Craftwright.pending_peer_request = {
        remoteID = data.remoteID,
        character = sender,
        permissions = data.permissions,
    }
    Craftwright.OnPendingPeerAdded()
end

function CraftwrightComm:HavePendingPeerRequest()
    return Craftwright.pending_peer_request ~= nil
end

function CraftwrightComm:GetPendingPeerRequestCharacter()
    return Craftwright.pending_peer_request.character
end

function CraftwrightComm:GetPendingPeerRequestPermissions()
    local perms = Craftwright.pending_peer_request.permissions

    -- Very inefficient, but rarely used.
    local result = {}
    for _, perm in ipairs(perms) do
        local strings = CraftwrightComm.PermissionStrings[perm]
        table.insert(result, L(strings.name) .. ' (' .. L(strings.desc) .. ')')
    end
    return table.concat(result, '\n')
end

function CraftwrightComm:AcceptPeerRequest(nickname)
    Craftwright.pending_peer_request.nickname = nickname
    AcceptPeerRequest_(Craftwright.pending_peer_request)

    InitMyUUID()
    CraftwrightComm:Transmit({
        result = CraftwrightComm.Result.OK,
        result_data = {
            remoteID = Craftwright.DB.settings.my_uuid,
        },
    }, CraftwrightComm.Operations.Handshake, Craftwright.pending_peer_request.character)

    Craftwright.pending_peer_request = nil
    Craftwright.OnPendingPeerAccepted()
end

function CraftwrightComm:RejectPeerRequest()
    CraftwrightComm:Transmit(
        { result = CraftwrightComm.Result.UserDenied },
        CraftwrightComm.Operations.Handshake,
        Craftwright.pending_peer_request.character
    )

    Craftwright.pending_peer_request = nil
end

local function SendMessage(encoded, target)
    CraftwrightComm:SendCommMessage(CRAFTWRIGHT_COMM_PREFIX, encoded, 'WHISPER', target)
end

-- There is weirdly no way to test if a player is online. Originally, we tested
-- if characters were online by the lack of an error message when sending a
-- message. Unfortunately, it seems that at least in Aug 2024, you can
-- successfully send messages to your own characters that have been offline for
-- hours, so that test is out the window. The solution is actually better
-- though. Since we always ping around the latest information on login, and we
-- know only one character per account can be logged in, we can group our
-- characters by account and know that the last one that sent us a message is
-- the one that is online. If that one doesn't work any more, that's fine - when
-- another logs in, it will tell us and we'll save that. The only time we need
-- to ping multiple remote targets is on login when we are announcing ourselves
-- and waiting for replies.
local IgnoreOfflineMessages = {}
IgnoreOfflineMessages.__index = IgnoreOfflineMessages

function IgnoreOfflineMessages:new(targets, encoded)
    local self = setmetatable({}, IgnoreOfflineMessages)

    for _, accountTargets in pairs(targets) do
        for target, _ in pairs(accountTargets) do
            -- If we've messaged a target successfully already, we try that
            -- target first and test for success before sending to others.
            self.filtered = self.filtered or {}

            local filter = ERR_CHAT_PLAYER_NOT_FOUND_S:gsub('%%s', target)
            self.filtered[target] = { filter }

            -- On non-connected realms, something below us auto-removes the
            -- realm name from the target. It even happens on connected
            -- realms if the the characters are on the same realm, so we do
            -- this unconditionally.
            filter = ERR_CHAT_PLAYER_NOT_FOUND_S:gsub('%%s', Craftwright.NameAndRealmToName(target))
            table.insert(self.filtered[target], filter)
        end
    end

    local function CreateOfflineChatFilter(filtered)
        Craftwright.Utils.printTable('Created chat filter. Ignoring', filtered)
        return function(self, event, msg)
            if filtered then
                for char, filter in pairs(filtered) do
                    for _, f in ipairs(filter) do
                        if msg == f then
                            return true
                        end
                    end
                end
            end
        end
    end

    self.filter = CreateOfflineChatFilter(self.filtered)

    ChatFrameUtil.AddMessageEventFilter('CHAT_MSG_SYSTEM', self.filter)

    return self
end

function IgnoreOfflineMessages:Clear()
    -- 30 is hopefully overkill here, but it's not really harmful as people are
    -- not likely to message their own offline alts manually.
    C_Timer.After(30, function()
        ChatFrameUtil.RemoveMessageEventFilter('CHAT_MSG_SYSTEM', self.filter)
    end)
end

local function TransmitSerialized(serialized, target)
    local compressed = LibDeflate:CompressDeflate(serialized)
    local encoded = LibDeflate:EncodeForWoWAddonChannel(compressed)

    -- In responses, we're given an explicit character to send to, so we use it.
    -- Otherwise, generate a list of tarets based on our linked accounts. The
    -- offline message filter will hopefully be able to narrow that down to a
    -- character we already communicated with first so we don't have to send to
    -- every character every time.
    local targets = {}
    if target then
        if type(target) ~= 'table' then
            table.insert(targets, { [target] = true })
        else
            targets = target
        end
    else
        if not remoteTargets then
            targets = CreateInitialTargets()
            remoteTargets = {}
        else
            targets = remoteTargets
        end
    end

    Craftwright.Utils.printTable('targets', targets)

    local filter = IgnoreOfflineMessages:new(targets, encoded)

    for _, accountTargets in pairs(targets) do
        for target, _ in pairs(accountTargets) do
            Craftwright.Utils.printTable('Sending request to', target)
            SendMessage(encoded, target)
        end
    end

    filter:Clear()
end

local asyncPool = CreateFramePool('Frame', UIParent)

function CraftwrightComm:Transmit(data, operation, target)
    local msg = {
        operation = operation,
        version = Craftwright.CONST.COMM_VERSION,
        data = data,
    }

    msg.senderID = Craftwright.DB.settings.my_uuid

    Craftwright.Utils.printTable('Sending msg', msg)

    local handler = LibSerialize:SerializeAsync(msg)

    local processing = asyncPool:Acquire()
    processing:SetScript('OnUpdate', function()
        local completed, serialized = handler()
        if completed then
            processing:SetScript('OnUpdate', nil)
            asyncPool:Release(processing)
            TransmitSerialized(serialized, target)
        end
    end)

    -- OnUpdate won't fire if the frame is hidden, which is is by default when
    -- fetched from the pool.
    processing:Show()
end

local function ReceiveRemoteTarget(senderID, sender)
    remoteTargets[senderID] = { [sender] = time() }
    Craftwright.OnLinkedAccountStateChange()

    -- TODO: Connected realms - does sender come with the realm name?
    --local nameAndRealm = sender .. "-" .. GetRealmName();

    -- If we are receiving from a character that is not a crafter, save the name
    -- as a backup so we can find it again during future discovery phases.
    local backupChars = Craftwright.DB.realm.linked_accounts[senderID].backup_chars
    if
        not Craftwright.DB.characters[nameAndRealm]
        and not Craftwright.Utils.Contains(backupChars, sender)
    then
        table.insert(backupChars, sender)
        Craftwright.Utils.printTable('Updated backupChars', backupChars)
    end

    Craftwright.Utils.printTable('Updated remoteTargets', remoteTargets)
end

local function ReceiveDeserialized(msg, sender)
    Craftwright.Utils.printTable('Received msg', msg)

    if msg.operation == CraftwrightComm.Operations.Handshake then
        ReceiveHandshake(sender, msg.data)
    else
        if msg.version ~= Craftwright.CONST.COMM_VERSION then
            print(
                string.format(
                    L(LID.VERSION_MISMATCH),
                    msg.version,
                    Craftwright.CONST.COMM_VERSION
                )
            )
            return
        end

        local linkedAccounts = Craftwright.DB.realm.linked_accounts
        if not linkedAccounts or not linkedAccounts[msg.senderID] then
            Craftwright.Utils.printTable('Ignoring message from unknown account.', msg.senderID)
            return
        end

        local linkedAccount = linkedAccounts[msg.senderID]
        local hasFull =
            Craftwright.Utils.Contains(linkedAccount.permissions, CraftwrightComm.Permissions.Full)
        local hasAnalytics =
            Craftwright.Utils.Contains(linkedAccount.permissions, CraftwrightComm.Permissions.Analytics)

        if remoteTargets then
            ReceiveRemoteTarget(msg.senderID, sender)
        end

        if msg.operation == CraftwrightComm.Operations.Ping then
            ReceivePing(sender, msg.data, msg.senderID)
        elseif hasFull and msg.operation == CraftwrightComm.Operations.ShareCharacterData then
            ReceiveShareCharacterData(sender, msg.data, msg.senderID)
        elseif hasFull and msg.operation == CraftwrightComm.Operations.ShareCustomerOrder then
            ReceiveShareCustomerOrder(sender, msg.data, msg.senderID)
        elseif hasFull and msg.operation == CraftwrightComm.Operations.ShareCustomGreeting then
            ReceiveShareCustomGreeting(sender, msg.data, msg.senderID)
        elseif hasFull and msg.operation == CraftwrightComm.Operations.ShareCustomExplanations then
            ReceiveShareCustomExplanations(sender, msg.data, msg.senderID)
        elseif
            (hasFull or hasAnalytics)
            and msg.operation == CraftwrightComm.Operations.ShareAnalytics
        then
            ReceiveShareAnalytics(sender, msg.data, msg.senderID)
        end
    end
end

function CraftwrightComm:OnCommReceived(prefix, payload, distribution, sender)
    if issecretvalue(payload) then return end

    Craftwright.Utils.printTable('Received from', sender)
    Craftwright.Utils.printTable('distribution', distribution)
    if not Craftwright.State.realmID or string.find(sender, '-') == nil then
        -- We're not on a connected realm, so hardcode the sender's realm to our
        -- own. I'm hitting some weird cases where my chat auto-completes the
        -- character name to a character of mine by the same name on a different
        -- realm. On connected realms, we just have to hope the infra puts the
        -- realm in the sender name already, which it seems to.
        --
        -- Even on connected realms, it seems that the sender realm is erased if
        -- it's the same realm, and then we can't even send a reply, so we also
        -- check for -
        sender = Craftwright.GetUnitName(sender, true)
    end

    if prefix ~= CRAFTWRIGHT_COMM_PREFIX then
        return
    end

    local decoded = LibDeflate:DecodeForWoWAddonChannel(payload)
    if not decoded then
        return
    end

    local decompressed = LibDeflate:DecompressDeflate(decoded)
    if not decompressed then
        return
    end

    local handler = LibSerialize:DeserializeAsync(decompressed)
    local processing = asyncPool:Acquire()
    processing:SetScript('OnUpdate', function()
        local completed, success, deserialized = handler()
        if completed then
            processing:SetScript('OnUpdate', nil)
            asyncPool:Release(processing)
            if not success then
                return
            end
            ReceiveDeserialized(deserialized, sender)
        end
    end)

    -- OnUpdate won't fire if the frame is hidden, which is is by default when
    -- fetched from the pool.
    processing:Show()
end

function CraftwrightComm:LinkState(sourceID)
    if not remoteTargets or remoteTargets[sourceID] == nil then
        return nil
    end
    return next(remoteTargets[sourceID])
end
