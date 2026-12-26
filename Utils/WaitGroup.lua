local Craftwright = select(2, ...)

Craftwright.WaitGroup = Craftwright.Object:extend()

function Craftwright.WaitGroup:new(onFinish)
    self.counter = 0
    self.onFinish = onFinish
    self.isClosed = false
end

function Craftwright.WaitGroup:Add()
    self.counter = self.counter + 1
end

function Craftwright.WaitGroup:Done()
    self.counter = self.counter - 1
    self:Check()
end

-- Call this when you are done adding new tasks
function Craftwright.WaitGroup:Close()
    self.isClosed = true
    self:Check()
end

function Craftwright.WaitGroup:Check()
    if self.isClosed and self.counter <= 0 then
        if self.onFinish then
            self.onFinish()
        end
    end
end
