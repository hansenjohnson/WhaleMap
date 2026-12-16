## proc_azura_live ##
# process survey data from azura consultant group

# input -------------------------------------------------------------------

# data directory
ddir = 'data/raw/azura/live/'

# outputs
obs_file = 'data/interim/azura_live_obs.rds'
eff_file = 'data/interim/azura_live_eff.rds'

# setup -------------------------------------------------------------------

suppressPackageStartupMessages(library(readxl))
source('R/functions.R')

# read in spp and obs keys
levs = c('FIWH', 'RIWH', 'SEWH', 'HUWH', 'BLWH')
labs = c('fin','right','sei','humpback','blue')

# process -----------------------------------------------------------------

# list database files
flist = list.files(path = ddir, pattern = '*.xls', full.names = T, recursive = T)

# list fnames for comparison
fnames = tolower(basename(flist))

OBS = EFF = vector('list', length(flist))
for(ii in seq_along(OBS)){
  
  # define ifile
  ifile = flist[[ii]]
  iname = fnames[[ii]]
  
  # extract sightings and species codes
  obs = read_excel(ifile)
  
  if(nrow(obs)>0){
    
    # isolate time strings
    tmp_time = substr(as.character(obs$Time), 11, 19)
    tmp_date = substr(as.character(obs$Date), 0, 10)
    
    # format
    obs = obs %>%
      transmute(
        time = with_tz(as.POSIXct(paste0(Time), format = '%m/%d/%y %H:%M:%S', tz = 'America/New_York'), tz = 'UTC'),
        date = as.Date(Date),
        year = year(date),
        yday = yday(date),
        lat = Latitude,
        lon = Longitude,
        species = SpeciesCode,
        score = 'definite visual',
        number = GroupSize,
        calves = Calves,
        platform = 'plane',
        name = 'azura',
        id = paste0(date, '_', platform, '_', name),
        source = 'WhaleMap'
      ) %>%
      filter(!is.na(species)) %>% 
      config_observations()
    
    # convert species codes
    obs$species = factor(obs$species, levels = levs, labels = labs)
    
    # fix calves number
    obs$calves[obs$calves == -9] = NA
  } else {
    obs = config_observations(data.frame())
  }
  # store obs
  OBS[[ii]] = obs
  
  # extract tracks
  eff = read_excel(ifile)
  
  # isolate time strings
  tmp_time = substr(as.character(eff$Time), 11, 19)
  tmp_date = substr(as.character(eff$Date), 0, 10)
  
  # format
  eff = eff %>%
    transmute(
      time = with_tz(as.POSIXct(paste0(Time), format = '%m/%d/%y %H:%M:%S', tz = 'America/New_York'), tz = 'UTC'),
      date = as.Date(Date),
      year = year(date),
      yday = yday(date),
      lat = Latitude,
      lon = Longitude,
      speed = NA,
      altitude = NA,
      platform = 'plane',
      name = 'azura',
      id = paste0(date, '_', platform, '_', name),
      source = 'WhaleMap'
    ) %>%
    arrange(time) %>%
    config_tracks()
  
  # store
  EFF[[ii]] = eff
}

# collapse data
observations = bind_rows(OBS)
effort = bind_rows(EFF)

# save
saveRDS(observations, file = obs_file)
saveRDS(effort, file = eff_file)
