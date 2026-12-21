-- Plays music according to which app you are using
-- TODO: add project per project music support
-- TODO: add a config flag for play music automatically
-- Contusic = Contextual Music
HPR.authorName = "Plexescor"
HPR.extensionName = "Contusic"
HPR.versionSupport = { "0.9.17" }

local canPlay = true
local isPlaying = false

local incompleteCommand = "mpv --no-video --ytdl-format=bestaudio "

local BUFFER_TIME = 30000 -- 30k MS for the user to get back into the window for which the 
-- songs were playign after which we will stop the songs
local CodingSongs = 
{
	"https://www.youtube.com/watch?v=aE71S4VBztI&list=RDaE71S4VBztI&index=1&pp=8AUB", -- Napolean phonk
	"https://www.youtube.com/watch?v=YJpeJwHsvI8&list=RDaE71S4VBztI&index=3&pp=8AUB", -- Non phonk - Odnogo
	"https://www.youtube.com/watch?v=8mtxEbvzkHs&list=RDaE71S4VBztI&index=4&pp=8AUB", -- Non phone - Matushka
	"https://www.youtube.com/watch?v=OVh0bMNSFss&list=RDaE71S4VBztI&index=5&pp=8AUB", -- Gigachad phonk
	"https://www.youtube.com/watch?v=tSg_rARSw9w&list=RDaE71S4VBztI&index=6&pp=8AUB", -- Flower in a hurrican
	"https://www.youtube.com/watch?v=W2MpGCL8-9o&list=RDaE71S4VBztI&index=7&pp=8AUB", -- Beggin'
	"https://www.youtube.com/watch?v=aad3_nUBHE8&list=RDaE71S4VBztI&index=8&pp=8AUB", -- Undress Rehearsal phonk
	"https://www.youtube.com/watch?v=UvhkjVBBKiU&list=RDaE71S4VBztI&index=10&pp=8AUB", -- Dracula
	"https://www.youtube.com/watch?v=vMCe31m964A&list=RDaE71S4VBztI&index=11&pp=8AUB", -- MONTAGEM SUPERSONIC phonk
	"https://www.youtube.com/watch?v=jADTdg-o8i0&list=RDaE71S4VBztI&index=14&pp=8AUB", -- Hass Hass
	"https://www.youtube.com/watch?v=Cjp6RVrOOW0&list=RDaE71S4VBztI&index=16&pp=8AUB", -- Dancin
	"https://www.youtube.com/watch?v=Hd5nXTyaXZg&list=RDaE71S4VBztI&index=20&pp=8AUB", -- MONTAGEM RUGADA phonk
	"https://www.youtube.com/watch?v=x5Oag4hISgU&list=RDaE71S4VBztI&index=22&pp=8AUB", -- Rasputin
	"https://www.youtube.com/watch?v=JjPtDl6EJ3o&list=RDaE71S4VBztI&index=26&pp=8AUB", -- MONTAGEM XONADA
	"https://www.youtube.com/watch?v=65Mb6GcqZ6A&list=RDaE71S4VBztI&index=41&pp=8AUB", -- Matadora
	"https://www.youtube.com/watch?v=DQzWwytmQhU", -- Confess your love phonk
	"https://www.youtube.com/watch?v=qF0PdgefNMY&pp=0gcJCeIIAYcqIYzv", -- Judus x Gojo vs Sukuna
	"https://www.youtube.com/watch?v=Kii1mdfiX3Y", -- Metamorphosis
	"https://www.youtube.com/watch?v=kPa7bsKwL-c&list=RDkPa7bsKwL-c&index=1&pp=8AUB", -- Die with a smile
	"https://www.youtube.com/watch?v=JgDNFQ2RaLQ&list=RDkPa7bsKwL-c&index=6&pp=8AUB", -- Sapphire
	"https://www.youtube.com/watch?v=eVli-tstM5E&list=RDkPa7bsKwL-c&index=4&pp=8AUB", -- Espresso
	"https://www.youtube.com/watch?v=Pkh8UtuejGw&list=RDkPa7bsKwL-c&index=10&pp=8AUB", -- Senorita
	"https://www.youtube.com/watch?v=JGwWNGJdvx8&list=RDkPa7bsKwL-c&index=13&pp=8AUB0gcJCeIIAYcqIYzv", -- Shape of you
	"https://www.youtube.com/watch?v=mRD0-GxqHVo&list=RDkPa7bsKwL-c&index=25&pp=8AUB" -- Heat waves (note, not my fav tho)
}

function playSong(song)
	HPR.runSystemCommand(incompleteCommand .. "\"" .. song .. "\"" .. " &")
end

function playCodingSongs()
	local playlistArgs = ""
	for index, song in ipairs(CodingSongs) do
		playlistArgs = playlistArgs .. "\"" .. song .. "\" "
	end
	local cmd = incompleteCommand .. "--shuffle " .. playlistArgs .. "> /tmp/contusic_mpv.log 2>&1 < /dev/null &"
	HPR.runSystemCommand(cmd)
end

function killMPV()
	HPR.runSystemCommand("pkill -x mpv")
end

function init()
	HPR.log(HPR.extensionName, "Initialised")
	local bufferTime = HPR.readCsv("contusic.csv", "music-stop-timeout")
	if bufferTime ~= nil and bufferTime ~= "" then
		local num = tonumber(bufferTime)
		if num ~= nil then
			BUFFER_TIME = math.floor(num)
		else
			HPR.log(HPR.extensionName, "Invalid music-stop-timeout value in contusic.csv, ignoring: " .. tostring(bufferTime))
		end
	else
		HPR.writeCsv("contusic.csv", "music-stop-timeout", 30000)
	end
	return 1000
end

local currentBuffer = 0
function onTick(deltaMs)

	if canPlay and not isPlaying then
		-- Play the music
		if HPR.getAlias(HPR.getCurrentWindow()) == "Visual Studio Code" then -- hardcode this
			isPlaying = true
			playCodingSongs()
		end
	elseif isPlaying then
		if not (HPR.getAlias(HPR.getCurrentWindow()) == "Visual Studio Code") then
			currentBuffer = currentBuffer + deltaMs
		end
		if currentBuffer > BUFFER_TIME then
			currentBuffer = 0
			isPlaying = false
			canPlay = true
			killMPV()
		end
	else
		killMPV()
		-- stop the music
	end
end

function onExit()
	killMPV()
end

function onAction()
	if canPlay then
		HPR.showUiPopup("Do you want to stop music?", "No", "Yes", 
		function(buttonID)
			if  buttonID == 1 then
				canPlay = false
				isPlaying = false
				killMPV()
				HPR.log(HPR.extensionName, "Stopped playing music")
			end
		end)
	elseif not canPlay then
		HPR.showUiPopup("Do you want to play music?", "No", "Yes", 
		function(buttonID)
			if  buttonID == 1 then
				canPlay = true
				HPR.log(HPR.extensionName, "Started playing music")
			end
		end)
	end
end