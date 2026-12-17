CreateThread(function()
    Wait(30000)

    while true do
        local total, lowest, windows = 0, nil, 0

        for _ = 1, 6 do
            local frames, time = GetFrameCount(), GetGameTimer()
            local paused = IsPauseMenuActive()
            Wait(5000)
            local elapsed = GetGameTimer() - time

            if not paused and not IsPauseMenuActive() and not IsScreenFadedOut() and elapsed > 0 then
                local fps = (GetFrameCount() - frames) * 1000 / elapsed
                total, windows = total + fps, windows + 1
                lowest = math.min(lowest or fps, fps)
            end
        end

        if windows >= 3 then
            local avg = math.floor(total / windows + 0.5)
            TriggerServerEvent('lag-finder:fps', avg, math.min(math.floor(lowest), avg))
        end
    end
end)

local open = false

RegisterNetEvent('lag-finder:open', function(data)
    open = true
    SetNuiFocus(true, true)
    SendNUIMessage({ type = 'open', data = data })
end)

RegisterNetEvent('lag-finder:data', function(data)
    if open then
        SendNUIMessage({ type = 'data', data = data })
    end
end)

RegisterNetEvent('lag-finder:message', function(text)
    if open then
        SendNUIMessage({ type = 'message', text = text })
    end
end)

RegisterNUICallback('close', function(_, cb)
    open = false
    SetNuiFocus(false, false)
    cb(1)
end)

RegisterNUICallback('action', function(body, cb)
    if open then
        TriggerServerEvent('lag-finder:action', body.name, body.value)
    end

    cb(1)
end)

RegisterNUICallback('waypoint', function(body, cb)
    SetNewWaypoint((tonumber(body.x) or 0) + 0.0, (tonumber(body.y) or 0) + 0.0)
    cb(1)
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and open then
        SetNuiFocus(false, false)
    end
end)
