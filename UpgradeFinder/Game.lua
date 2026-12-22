local _, UF = ...
-- Flappy Gryphon: an optional game for long scans. Click to flap and fly
-- through the gaps. It never starts or closes by itself, and it pauses while
-- the finder is hidden.
local size, topBar, birdX = 34, 34, 90
local gravity, flap = 900, -290
local pillarWidth, spacing, maxShift = 46, 240, 95

function UF.createGame(parent, area, makeButton, makeLabel)
    local game = CreateFrame("Frame","UpgradeFinderGame",parent)
    game:SetAllPoints(area)
    game:SetFrameLevel((area:GetFrameLevel() or 0)+20)
    game:EnableMouse(true)
    game:EnableMouseWheel(true)
    game:SetScript("OnMouseWheel",function() end)
    local background = game:CreateTexture(nil,"BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(.09,.13,.2,1)
    local bar = game:CreateTexture(nil,"BORDER")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(topBar)
    bar:SetColorTexture(.07,.055,.045,1)

    local scoreText = makeLabel(game,"GameFontNormal")
    scoreText:SetPoint("TOPLEFT",10,-10)
    local close = makeButton(game,"Close",120,function() game:Hide() UF.draw() end)
    close:SetPoint("TOPRIGHT",-8,-5)
    local ready = makeLabel(game,"GameFontHighlight")
    ready:SetPoint("RIGHT",close,"LEFT",-10,0)
    ready:SetTextColor(.4,1,.5)
    local message = makeLabel(game,"GameFontNormalLarge")
    message:SetPoint("CENTER",0,16)
    message:SetJustifyH("CENTER")

    local bird = game:CreateTexture(nil,"OVERLAY")
    bird:SetSize(size,size)
    bird:SetTexture("Interface\\Icons\\Ability_Mount_Gryphon_01")

    -- phase is "ready", "flying" or "crashed". y is the gryphon's top edge,
    -- measured down from the top bar like every other height here.
    local state = {phase="ready",score=0,y=0,speed=0,since=0,pillars={}}
    game.state = state
    local pool = {}

    local function fieldHeight() return math.max(1,game:GetHeight()-topBar) end
    local function showScore()
        scoreText:SetText(("Flappy Gryphon   •   Score %d   •   Best %d"):format(state.score,UF.db.flightBest or 0))
    end
    local function addPillar(x)
        local height, last = fieldHeight(), state.pillars[#state.pillars]
        -- Gaps narrow slowly from 140 to 105.
        local gap = math.min(height*.45,math.max(105,140-state.score))
        local lowest, highest = height-gap-16, 16
        if last then
            lowest = math.min(lowest,last.top+maxShift)
            highest = math.max(highest,last.top-maxShift)
        end
        state.pillars[#state.pillars+1] = {x=x,gap=gap,
            top=highest+math.random()*math.max(0,lowest-highest)}
    end

    local function block(texture, left, right, top, bottom)
        texture:SetShown(right > left and bottom > top)
        texture:ClearAllPoints()
        texture:SetPoint("TOPLEFT",left,-(topBar+top))
        texture:SetSize(math.max(1,right-left),math.max(1,bottom-top))
    end
    local function render()
        local width, height = game:GetWidth(), fieldHeight()
        bird:ClearAllPoints()
        bird:SetPoint("TOPLEFT",birdX,-(topBar+state.y))
        bird:SetRotation(math.max(-.6,math.min(.4,-state.speed/700)))
        for i=1,math.max(#pool,#state.pillars) do
            local art, pillar = pool[i], state.pillars[i]
            if not art then
                art = {}
                for part=1,4 do
                    art[part] = game:CreateTexture(nil,part <= 2 and "ARTWORK" or "OVERLAY")
                    art[part]:SetColorTexture(unpack(part <= 2 and {.42,.35,.26,1} or {.65,.5,.3,1}))
                end
                pool[i] = art
            end
            if pillar then
                -- Trim at the edges so pillars never draw outside the window.
                local left, right = math.max(0,pillar.x), math.min(width,pillar.x+pillarWidth)
                local bottom = pillar.top+pillar.gap
                block(art[1],left,right,0,pillar.top)
                block(art[2],left,right,bottom,height)
                block(art[3],left,right,pillar.top-6,pillar.top)
                block(art[4],left,right,bottom,bottom+6)
            else
                for part=1,4 do art[part]:Hide() end
            end
        end
    end

    local function reset()
        state.phase, state.score, state.speed, state.since = "ready",0,0,0
        state.y, state.pillars = fieldHeight()*.4, {}
        message:SetText("Click to flap")
        message:Show()
        showScore()
        render()
    end
    local function crash()
        state.phase, state.since = "crashed",0
        local best = state.score > (UF.db.flightBest or 0)
        if best then UF.db.flightBest = state.score end
        message:SetText((best and "New best: %d!" or "You cleared %d"):format(state.score) .. "\nClick to fly again")
        message:Show()
        showScore()
    end
    local function step(dt)
        local height = fieldHeight()
        state.speed = state.speed+gravity*dt
        state.y = math.max(0,state.y+state.speed*dt)
        if state.y == 0 then state.speed = math.max(0,state.speed) end
        local advance = math.min(230,150+state.score*2)*dt
        for _,pillar in ipairs(state.pillars) do pillar.x = pillar.x-advance end
        if state.pillars[1] and state.pillars[1].x < -pillarWidth then table.remove(state.pillars,1) end
        local last = state.pillars[#state.pillars]
        if not last or last.x <= game:GetWidth()-spacing then addPillar(game:GetWidth()) end
        -- The hit box is a little smaller than the icon, in the player's favor.
        local left, right = birdX+5, birdX+size-5
        local top, bottom = state.y+5, state.y+size-5
        for _,pillar in ipairs(state.pillars) do
            if right > pillar.x and left < pillar.x+pillarWidth and
                (top < pillar.top or bottom > pillar.top+pillar.gap) then return crash() end
            if not pillar.cleared and pillar.x+pillarWidth <= left then
                pillar.cleared = true
                state.score = state.score+1
                showScore()
            end
        end
        if bottom >= height then crash() end
    end

    game:SetScript("OnMouseDown",function()
        -- Ignore the last frantic clicks of a round.
        if state.phase == "crashed" then
            if state.since >= .6 then reset() end
            return
        end
        if state.phase == "ready" then
            state.phase = "flying"
            message:Hide()
        end
        state.speed = flap
    end)
    game:SetScript("OnUpdate",function(_,dt)
        state.since = state.since+dt
        if state.phase ~= "flying" then return end
        -- Small steps keep a stutter from throwing the gryphon through a pillar.
        dt = math.min(dt,.1)
        while dt > 0 and state.phase == "flying" do
            step(math.min(dt,1/60))
            dt = dt-1/60
        end
        render()
    end)
    game:SetScript("OnSizeChanged",function()
        if state.phase == "ready" then reset() else render() end
    end)

    -- Results never interrupt a round. They only offer the way back.
    function game.refresh()
        local loading = UF.loading()
        ready:SetText(loading and "" or "Scan finished!")
        close:SetText(loading and "Close" or "Show results")
    end
    function game.play()
        game.refresh()
        game:Show()
        reset()
    end
    game:Hide()
    return game
end
