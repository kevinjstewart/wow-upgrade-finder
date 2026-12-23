local _, UF = ...
-- Flappy Gryphon: an optional game for long scans. Click or press Space to
-- flap and fly through the gaps. It never starts or closes by itself, and it
-- pauses while the finder is hidden. scripts/game-art.py draws the artwork.
local media = "Interface\\AddOns\\UpgradeFinder\\Flight"
local topBar, groundHeight, birdX, birdSize = 34, 30, 170, 74
-- The hit box covers head and body only. Wings, tail and claws are free.
local hitX, hitY = 17, 11
local gravity, flap, maxFall = 1150, -340, 430
-- The next gap may be further up than down: a flap climbs at once, but nothing
-- makes the gryphon fall faster.
local towerWidth, capWidth, capHeight, spacing, maxClimb, maxDrop = 52, 62, 31, 235, 110, 70
local coinReach = 9
local sceneTurn = 15

-- Wing positions in FlightSprites, and the order they play in after a flap.
local cells = {{0,0},{1,0},{2,0},{3,0},{0,1},{1,1},{2,1}}
local hurtCell, flapFrames, flapRate = 7, {2,3,4,5,5,6,3,2,1}, 26

local medals = {
    {score=10,name="Bronze",color={.85,.52,.28}},
    {score=25,name="Silver",color={.82,.87,.95}},
    {score=50,name="Gold",color={1,.8,.22}},
    {score=100,name="Epic",color={.74,.38,1}},
}

-- Day, sunset, night and dawn. Colors: sky top, sky bottom, peaks, forest,
-- clouds, sun or moon, and the light on the towers and the ground.
local scenes = {
    {.22,.52,.85, .74,.90,.98, .60,.74,.92, .36,.62,.42, 1,1,1, 1,.95,.70, 1,1,1, orb=.80,stars=0},
    {.30,.22,.50, 1,.62,.36, .66,.42,.56, .36,.28,.36, 1,.74,.62, 1,.72,.35, 1,.84,.74, orb=.52,stars=0},
    {.03,.05,.15, .13,.21,.42, .21,.28,.48, .09,.16,.24, .34,.42,.62, .88,.93,1, .54,.61,.86, orb=.84,stars=1},
    {.26,.36,.64, .99,.76,.70, .60,.56,.74, .30,.42,.42, 1,.87,.86, 1,.88,.66, .94,.90,.94, orb=.60,stars=.2},
}

local function clamp(value, low, high) return math.max(low,math.min(high,value)) end

function UF.createGame(parent, area, makeButton, makeLabel)
    local game = CreateFrame("Frame","UpgradeFinderGame",parent)
    game:SetAllPoints(area)
    game:SetFrameLevel((area:GetFrameLevel() or 0)+20)
    game:EnableMouse(true)
    game:EnableMouseWheel(true)
    game:SetScript("OnMouseWheel",function() end)
    -- Everything in the world is clipped to the field. The world moves a
    -- little when the gryphon crashes, the score and messages don't.
    local field = CreateFrame("Frame",nil,game)
    field:SetPoint("TOPLEFT",0,-topBar)
    field:SetPoint("BOTTOMRIGHT")
    field:SetClipsChildren(true)
    local world = CreateFrame("Frame",nil,field)
    world:SetAllPoints()
    local hud = CreateFrame("Frame",nil,field)
    hud:SetAllPoints()
    hud:SetFrameLevel((world:GetFrameLevel() or 0)+5)

    -- phase is "ready", "flying", "paused" or "crashed". y is the middle of
    -- the gryphon, measured down from the top of the field like every height.
    local state = {phase="ready",score=0,y=0,speed=0,since=0,made=0,pillars={}}
    game.state = state
    local clock, travel, angle, wingTime, shake, pop = 0,0,0,1,0,0
    local oldBest, landed, spaceHeld = 0, false, false

    local function fieldHeight() return math.max(1,game:GetHeight()-topBar) end
    local function floorHeight() return math.max(1,fieldHeight()-groundHeight) end
    local function best() return UF.db.flightBest or 0 end
    local function playSound(name)
        if not UF.db.flightMuted then PlaySoundFile(media .. name .. ".ogg","SFX") end
    end

    -- Drawing helpers. Smooth sub-pixel movement needs grid snapping off.
    local function picture(owner, layer, level, file, wrapX, wrapY)
        local texture = owner:CreateTexture(nil,layer,nil,level)
        if file then
            texture:SetTexture(media .. file,wrapX or "CLAMP",wrapY or "CLAMP")
        else
            texture:SetColorTexture(1,1,1,1)
        end
        texture:SetSnapToPixelGrid(false)
        texture:SetTexelSnappingBias(0)
        return texture
    end
    local function part(layer, level, left, right, top, bottom)
        local texture = picture(world,layer,level,"Parts")
        texture:SetTexCoord(left/512,right/512,top/256,bottom/256)
        return texture
    end
    local function center(texture, x, y) texture:SetPoint("CENTER",world,"TOPLEFT",x,-y) end
    local function words(owner, height)
        local text = makeLabel(owner,"GameFontNormalLarge")
        text:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF",height,"OUTLINE")
        text:SetJustifyH("CENTER")
        return text
    end

    -- Scenery, from back to front.
    local sky = picture(world,"BACKGROUND",-8)
    sky:SetPoint("TOPLEFT",-10,10)
    sky:SetPoint("BOTTOMRIGHT",10,-10)
    local stars = {}
    for i=1,36 do
        local star = picture(world,"BACKGROUND",-7)
        local size = i%6 == 0 and 2.4 or 1.5
        star:SetSize(size,size)
        stars[i] = {art=star,x=(i*.381966)%1,y=(i*.2360)%.6,phase=i*1.7}
    end
    local orb = part("BACKGROUND",-6,0,128,112,240)
    orb:SetSize(124,124)
    local clouds = {}
    for i=1,5 do
        local size, second = .42+(i*.37)%.5, i%2 == 0
        local cloud = part("BACKGROUND",-5,second and 256 or 0,second and 512 or 256,0,96)
        cloud:SetSize(256*size,96*size)
        cloud:SetAlpha(.55+size*.4)
        clouds[i] = {art=cloud,width=256*size,x=i*211,y=.06+((i*.43)%1)*.36,speed=.05+size*.12}
    end
    local function strip(level, file, height, bottom)
        local texture = picture(world,"BACKGROUND",level,file,"REPEAT")
        texture:SetPoint("BOTTOMLEFT",-10,bottom)
        texture:SetPoint("BOTTOMRIGHT",10,bottom)
        texture:SetHeight(height)
        return texture
    end
    local peaks = strip(-4,"Scenery",166,groundHeight+26)
    local forest = strip(-3,"Scenery",150,groundHeight-6)
    local ground = picture(world,"ARTWORK",5,"Ground","REPEAT")
    ground:SetPoint("BOTTOMLEFT",-10,-10)
    ground:SetPoint("BOTTOMRIGHT",10,-10)
    ground:SetHeight(groundHeight+15)

    local bird = picture(world,"OVERLAY",3,"Sprites")
    bird:SetSize(birdSize,birdSize)
    local shownCell
    local function pose(index)
        if shownCell == index then return end
        shownCell = index
        local x, y = cells[index][1]/4, cells[index][2]/2
        bird:SetTexCoord(x,x+.25,y,y+.5)
    end

    -- Feathers and coin sparks share one small pool.
    local bits, nextBit = {}, 0
    for i=1,20 do
        bits[i] = {art=picture(world,"OVERLAY",1,"Sprites"),life=0}
        bits[i].art:Hide()
    end
    local function toss(kind, x, y, speedX, speedY, life)
        nextBit = nextBit%#bits+1
        local bit = bits[nextBit]
        local feather = kind == "feather"
        bit.x, bit.y, bit.speedX, bit.speedY = x, y, speedX, speedY
        bit.life, bit.span, bit.feather = life, life, feather
        bit.turn, bit.spin = math.random()*6, (math.random()-.5)*7
        local left = feather and .875 or .75
        bit.art:SetTexCoord(left,left+.125,.5,.75)
        bit.art:SetVertexColor(1,feather and 1 or .85,feather and 1 or .3)
        local size = feather and 17 or 8
        bit.art:SetSize(size,size)
        bit.art:Show()
    end

    -- The bar above the field.
    local bar = game:CreateTexture(nil,"BORDER")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(topBar)
    bar:SetColorTexture(.07,.055,.045,1)
    local title = makeLabel(game,"GameFontNormal")
    title:SetPoint("TOPLEFT",10,-10)
    local close = makeButton(game,"Close",120,function() game:Hide() UF.draw() end)
    close:SetPoint("TOPRIGHT",-8,-5)
    local sound
    local function showSound() sound:SetText(UF.db.flightMuted and "Sound: Off" or "Sound: On") end
    sound = makeButton(game,"Sound: On",90,function()
        UF.db.flightMuted = not UF.db.flightMuted or nil
        showSound()
    end)
    sound:SetPoint("RIGHT",close,"LEFT",-6,0)
    local ready = makeLabel(game,"GameFontHighlight")
    ready:SetPoint("RIGHT",sound,"LEFT",-10,0)
    ready:SetTextColor(.4,1,.5)

    -- The score sits in its own frame so it can jump when it changes.
    local scoreFrame = CreateFrame("Frame",nil,hud)
    scoreFrame:SetSize(10,10)
    scoreFrame:SetPoint("CENTER",hud,"TOP",0,-32)
    local scoreText = words(scoreFrame,34)
    scoreText:SetPoint("CENTER")
    scoreText:SetTextColor(1,1,1)
    local heading = words(hud,30)
    heading:SetPoint("CENTER",0,62)
    local prompt = words(hud,16)
    prompt:SetPoint("CENTER",0,28)
    prompt:SetTextColor(1,1,1)
    local flash = hud:CreateTexture(nil,"BACKGROUND")
    flash:SetAllPoints()
    flash:SetColorTexture(1,1,1,1)
    flash:SetAlpha(0)

    -- The result card after a crash.
    local card = CreateFrame("Frame",nil,hud)
    card:SetSize(310,142)
    card:SetPoint("CENTER",0,4)
    local edge = card:CreateTexture(nil,"BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(.78,.6,.3,1)
    local fill = card:CreateTexture(nil,"BORDER")
    fill:SetPoint("TOPLEFT",2,-2)
    fill:SetPoint("BOTTOMRIGHT",-2,2)
    fill:SetColorTexture(.08,.065,.06,1)
    local medal = picture(card,"ARTWORK",0,"Sprites")
    medal:SetTexCoord(.75,.875,.5,.75)
    medal:SetSize(66,66)
    medal:SetPoint("TOPLEFT",22,-16)
    local medalName = makeLabel(card,"GameFontNormalSmall")
    medalName:SetPoint("TOP",medal,"BOTTOM",0,-3)
    medalName:SetJustifyH("CENTER")
    local cardScore = words(card,24)
    cardScore:SetPoint("TOPLEFT",112,-18)
    local cardBest = makeLabel(card,"GameFontHighlight")
    cardBest:SetPoint("TOPLEFT",112,-50)
    local cardNext = makeLabel(card,"GameFontHighlightSmall")
    cardNext:SetPoint("TOPLEFT",112,-72)
    cardNext:SetTextColor(.82,.77,.68)
    local again = makeLabel(card,"GameFontNormal")
    again:SetPoint("BOTTOM",0,13)
    again:SetText("Click or press Space to fly again")
    card:Hide()

    local function showScore()
        title:SetText(("Flappy Gryphon   •   Best %d"):format(best()))
        scoreText:SetText(tostring(state.score))
    end
    local function say(big, small)
        heading:SetText(big or "")
        heading:SetShown(big ~= nil)
        prompt:SetText(small or "")
        prompt:SetShown(small ~= nil)
        scoreText:SetShown(state.phase ~= "ready" and state.phase ~= "crashed")
    end
    local function saveBest()
        if state.score > best() then UF.db.flightBest = state.score end
    end

    -- The light changes every few points and blends over two seconds.
    local look, from, target, blend = {}, {}, nil, 1
    local function applyLook()
        sky:SetGradient("VERTICAL",CreateColor(look[4],look[5],look[6],1),CreateColor(look[1],look[2],look[3],1))
        peaks:SetVertexColor(look[7],look[8],look[9])
        forest:SetVertexColor(look[10],look[11],look[12])
        for _,cloud in ipairs(clouds) do cloud.art:SetVertexColor(look[13],look[14],look[15]) end
        orb:SetVertexColor(look[16],look[17],look[18])
        ground:SetVertexColor(look[19],look[20],look[21])
    end
    local function setScene(instant)
        local scene = scenes[math.floor(state.score/sceneTurn)%#scenes+1]
        if scene == target and not instant then return end
        for key,value in pairs(scene) do
            from[key] = look[key] or value
            if instant then look[key] = value end
        end
        target, blend = scene, instant and 1 or 0
        if instant then applyLook() end
    end

    local function addPillar(x)
        local height, last = floorHeight(), state.pillars[#state.pillars]
        -- Gaps narrow slowly from 140 to 106.
        local gap = math.min(height*.45,math.max(106,140-state.score*.6))
        local lowest, highest = height-gap-34, 34
        if last then
            lowest = math.min(lowest,last.top+maxDrop)
            highest = math.max(highest,last.top-maxClimb)
        end
        local pillar = {x=x,gap=gap,top=highest+math.random()*math.max(0,lowest-highest)}
        -- Coins hang near one edge of the gap: a point for a riskier line.
        state.made = state.made+1
        if state.made > 2 and math.random() < .45 then
            pillar.coin = pillar.top+gap/2+(gap/2-24)*(math.random() < .5 and -1 or 1)
        end
        state.pillars[#state.pillars+1] = pillar
    end

    -- Two tower halves and a coin per pillar, reused as pillars leave.
    local pool = {}
    local function pillarArt(i)
        local art = pool[i]
        if art then return art end
        art = {
            upper=picture(world,"BORDER",0,"Tower",nil,"REPEAT"),
            lower=picture(world,"BORDER",0,"Tower",nil,"REPEAT"),
            upperCap=part("BORDER",2,128,256,176,112),
            lowerCap=part("BORDER",2,128,256,112,176),
            coin=picture(world,"ARTWORK",0,"Sprites"),
        }
        art.upperCap:SetSize(capWidth,capHeight)
        art.lowerCap:SetSize(capWidth,capHeight)
        art.coin:SetTexCoord(.75,.875,.5,.75)
        art.coin:SetVertexColor(1,.82,.25)
        pool[i] = art
        return art
    end
    local function showPillar(art, pillar, height)
        local shown = pillar ~= nil
        art.upper:SetShown(shown)
        art.lower:SetShown(shown)
        art.upperCap:SetShown(shown)
        art.lowerCap:SetShown(shown)
        art.coin:SetShown(shown and pillar.coin ~= nil)
        if not shown then return end
        local x, bottom = pillar.x, pillar.top+pillar.gap
        local inset, tile = (capWidth-towerWidth)/2, towerWidth*2
        -- Stones are anchored to the gap, so they don't slide as heights vary.
        local size = pillar.top-capHeight+14
        art.upper:SetPoint("TOPLEFT",x+inset,12)
        art.upper:SetSize(towerWidth,math.max(1,size))
        art.upper:SetTexCoord(0,1,8-size/tile,8)
        art.upperCap:SetPoint("TOPLEFT",x,capHeight-pillar.top)
        size = height-bottom-capHeight+4
        art.lower:SetPoint("TOPLEFT",x+inset,-(bottom+capHeight-2))
        art.lower:SetSize(towerWidth,math.max(1,size))
        art.lower:SetTexCoord(0,1,0,size/tile)
        art.lowerCap:SetPoint("TOPLEFT",x,-bottom)
        art.upper:SetVertexColor(look[19],look[20],look[21])
        art.lower:SetVertexColor(look[19],look[20],look[21])
        art.upperCap:SetVertexColor(look[19],look[20],look[21])
        art.lowerCap:SetVertexColor(look[19],look[20],look[21])
        if pillar.coin then
            art.coin:SetSize(math.max(3,24*math.abs(math.cos(clock*3.2+pillar.top))),24)
            center(art.coin,x+capWidth/2,pillar.coin+math.sin(clock*4)*2)
        end
    end

    local function render(dt)
        local width, height = game:GetWidth(), fieldHeight()
        local floor = floorHeight()
        if blend < 1 then
            blend = math.min(1,blend+dt/2)
            for key,value in pairs(target) do look[key] = from[key]+(value-from[key])*blend end
            applyLook()
        end
        center(orb,width*.78-(travel*.006)%40,height*(1-look.orb))
        for _,star in ipairs(stars) do
            star.art:SetAlpha(look.stars*(.6+.4*math.sin(clock*2+star.phase)))
            center(star.art,star.x*width,star.y*height)
        end
        for _,cloud in ipairs(clouds) do
            local lane = width+cloud.width+60
            center(cloud.art,(cloud.x-travel*cloud.speed)%lane-cloud.width/2-30,cloud.y*height)
        end
        -- Half a texel in from each edge keeps the two strips from mixing.
        local span = (width+20)/(1024*166/128)
        local left = (travel*.12/1328)%1
        peaks:SetTexCoord(left,left+span,.002,.498)
        span, left = (width+20)/1200, (travel*.32/1200)%1
        forest:SetTexCoord(left,left+span,.502,.998)
        span, left = (width+20)/256, (travel/256)%1
        ground:SetTexCoord(left,left+span,0,(groundHeight+15)/64)
        for i=1,math.max(#pool,#state.pillars) do showPillar(pillarArt(i),state.pillars[i],floor) end

        for _,bit in ipairs(bits) do
            if bit.life > 0 then
                bit.life = bit.life-dt
                bit.speedY = bit.speedY+(bit.feather and 110 or 420)*dt
                if bit.feather then bit.speedY = math.min(bit.speedY,60) end
                bit.speedX = bit.speedX*(1-math.min(1,1.6*dt))
                bit.x, bit.y = bit.x+bit.speedX*dt, bit.y+bit.speedY*dt
                bit.turn = bit.turn+bit.spin*dt
                bit.art:SetRotation(bit.turn)
                bit.art:SetAlpha(clamp(bit.life/bit.span*2,0,1))
                center(bit.art,bit.x,bit.y)
                if bit.life <= 0 then bit.art:Hide() end
            end
        end

        wingTime = wingTime+dt
        if state.phase == "crashed" then
            pose(hurtCell)
        elseif state.phase == "ready" then
            pose(flapFrames[math.floor(clock*13)%#flapFrames+1])
        else
            pose(flapFrames[math.min(#flapFrames,math.floor(wingTime*flapRate)+1)])
        end
        bird:SetRotation(angle)
        -- The hit box is a little right of the middle of the picture.
        center(bird,birdX-6,state.y)
        pop = math.max(0,pop-dt*4)
        scoreFrame:SetScale(1+pop*.35)
        shake = math.max(0,shake-dt*2.6)
        world:ClearAllPoints()
        local shiftX, shiftY = math.sin(clock*71)*shake*7, math.cos(clock*59)*shake*7
        world:SetPoint("TOPLEFT",shiftX,shiftY)
        world:SetPoint("BOTTOMRIGHT",shiftX,shiftY)
        flash:SetAlpha(state.phase == "crashed" and math.max(0,.65-state.since*3.5) or 0)
    end

    local function reset()
        state.phase, state.score, state.speed, state.since, state.made = "ready",0,0,0,0
        state.y, state.pillars = floorHeight()*.45, {}
        angle, shake, landed = 0, 0, false
        oldBest = best()
        for _,bit in ipairs(bits) do
            bit.life = 0
            bit.art:Hide()
        end
        card:Hide()
        setScene(true)
        showScore()
        say("Flappy Gryphon","Click or press Space to flap")
        render(0)
    end
    local function showResult()
        local score, earned, following = state.score
        for _,entry in ipairs(medals) do
            if score >= entry.score then earned = entry
            elseif not following then following = entry end
        end
        if earned then medal:SetVertexColor(unpack(earned.color)) else medal:SetVertexColor(.3,.28,.27) end
        medalName:SetText(earned and earned.name or "No medal")
        cardScore:SetText(score > oldBest and "New best!" or "Score " .. score)
        cardBest:SetText(score > oldBest and ("Score %d   •   Old best %d"):format(score,oldBest) or ("Best %d"):format(best()))
        cardNext:SetText(following and ("%s medal at %d"):format(following.name,following.score) or "Every medal earned")
    end
    local function crash()
        state.phase, state.since = "crashed",0
        shake = 1
        saveBest()
        showScore()
        showResult()
        say()
        playSound("Crash")
        for _=1,9 do
            toss("feather",birdX,state.y,(math.random()-.6)*260,(math.random()-.75)*220,1+math.random()*.7)
        end
        -- Hop off whatever was hit, then fall.
        state.speed = math.min(state.speed,-190)
    end
    local function addPoint()
        state.score = state.score+1
        pop = 1
        showScore()
        setScene()
    end
    local function fall(dt)
        state.y = state.y+state.speed*dt+gravity*dt*dt/2
        state.speed = math.min(maxFall,state.speed+gravity*dt)
    end
    local function step(dt)
        fall(dt)
        if state.y < hitY then state.y, state.speed = hitY, math.max(0,state.speed) end
        local pillars = state.pillars
        local advance = math.min(240,170+state.score*1.2)*dt
        -- Hurry to the first tower, so a new round starts right away.
        if state.score == 0 and pillars[1] and pillars[1].x > birdX+250 then advance = advance*2.4 end
        travel = travel+advance
        for _,pillar in ipairs(pillars) do pillar.x = pillar.x-advance end
        if pillars[1] and pillars[1].x < -capWidth then table.remove(pillars,1) end
        local last = pillars[#pillars]
        if not last or last.x <= game:GetWidth()-spacing then addPillar(game:GetWidth()) end
        local left, right, top, bottom = birdX-hitX, birdX+hitX, state.y-hitY, state.y+hitY
        for _,pillar in ipairs(pillars) do
            -- The outer pixels of the ledge are forgiven.
            local near, far = pillar.x+3, pillar.x+capWidth-3
            if right > near and left < far and (top < pillar.top or bottom > pillar.top+pillar.gap) then
                return crash()
            end
            if pillar.coin and math.abs(pillar.x+capWidth/2-birdX) < hitX+coinReach and
                math.abs(pillar.coin-state.y) < hitY+coinReach then
                for i=1,7 do
                    toss("spark",birdX+16,pillar.coin,math.cos(i*.9)*110,math.sin(i*.9)*110-60,.45)
                end
                pillar.coin = nil
                addPoint()
                playSound("Coin")
            end
            if not pillar.cleared and far <= birdX then
                pillar.cleared = true
                addPoint()
                playSound("Gate")
            end
        end
        if bottom >= floorHeight() then crash() end
    end

    local function press()
        if state.phase == "crashed" then
            -- Ignore the last frantic clicks of a round.
            if state.since < .6 then return end
            reset()
        end
        local resumed = state.phase == "paused"
        if state.phase ~= "flying" then
            state.phase = "flying"
            say()
        end
        -- A forced flap could hit the ledge above, so only break the fall.
        if resumed then
            state.speed = math.min(0,state.speed)
            return
        end
        state.speed, wingTime = flap, 0
        playSound("Flap")
        if math.random() < .3 then toss("feather",birdX-16,state.y+4,-70,-20,.9) end
    end
    game:SetScript("OnMouseDown",press)

    -- Space flaps, every other key keeps working. The game may only change
    -- where keys go outside combat, so keys always go back to normal at once.
    local function inCombat() return InCombatLockdown and InCombatLockdown() end
    game:SetScript("OnKeyDown",function(_,key)
        if key ~= "SPACE" or inCombat() then return end
        game:SetPropagateKeyboardInput(false)
        C_Timer.After(0,function()
            if not inCombat() then game:SetPropagateKeyboardInput(true) end
        end)
        if not spaceHeld then
            spaceHeld = true
            press()
        end
    end)
    game:SetScript("OnKeyUp",function(_,key) if key == "SPACE" then spaceHeld = false end end)
    local function listen()
        spaceHeld = false
        if inCombat() then return game:EnableKeyboard(false) end
        game:SetPropagateKeyboardInput(true)
        game:EnableKeyboard(true)
    end
    game:SetScript("OnShow",listen)
    -- Coming back to a gryphon in free fall would be an unfair crash.
    game:SetScript("OnHide",function()
        saveBest()
        if state.phase ~= "flying" then return end
        state.phase = "paused"
        say("Paused","Click or press Space to keep flying")
    end)

    game:SetScript("OnUpdate",function(_,dt)
        -- A long stutter slows the game down for a moment instead of
        -- dropping the gryphon.
        dt = math.min(dt,.05)
        if state.phase == "paused" then return end
        clock, state.since = clock+dt, state.since+dt
        if state.phase == "ready" then
            travel = travel+90*dt
            state.y = floorHeight()*.45+math.sin(clock*3)*6
            prompt:SetAlpha(.75+.25*math.sin(clock*4))
        elseif state.phase == "crashed" then
            local floor = floorHeight()-hitY
            if not landed then
                fall(dt)
                angle = angle-7*dt
                if state.y >= floor then state.y, angle, landed = floor, -.4, true end
            end
            if state.since >= .6 and not card:IsShown() then card:Show() end
        else
            prompt:SetAlpha(1)
            local left = dt
            -- Small steps keep a stutter from skipping through a tower.
            while left > 0 and state.phase == "flying" do
                step(math.min(left,1/60))
                left = left-1/60
            end
            -- Nose up right after a flap, then tip over with speed.
            local aim = state.speed < 60 and .32 or math.max(-1.05,.32-(state.speed-60)/270)
            angle = angle+(aim-angle)*math.min(1,dt*(aim > angle and 22 or 9))
        end
        render(dt)
    end)
    game:SetScript("OnSizeChanged",function()
        if state.phase == "ready" then reset() else render(0) end
    end)

    -- Results never interrupt a round. They only offer the way back.
    function game.refresh()
        local loading = UF.loading()
        ready:SetText(loading and "" or "Scan finished!")
        close:SetText(loading and "Close" or "Show results")
    end
    function game.play()
        game.refresh()
        showSound()
        game:Show()
        reset()
    end
    setScene(true)
    game:Hide()
    return game
end
