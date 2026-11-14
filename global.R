# global.R
# WhaleMap - a Shiny app for visualizing whale survey data


# setup -------------------------------------------------------------------

suppressPackageStartupMessages(library(shiny))
suppressPackageStartupMessages(library(leaflet))
suppressPackageStartupMessages(library(htmltools))
suppressPackageStartupMessages(library(htmlwidgets))
suppressPackageStartupMessages(library(lubridate))
suppressPackageStartupMessages(library(oce))
suppressPackageStartupMessages(library(shinydashboard))
suppressPackageStartupMessages(library(ggplot2))
suppressPackageStartupMessages(library(plotly))
suppressPackageStartupMessages(library(leaflet.extras))
suppressPackageStartupMessages(library(sf))
suppressPackageStartupMessages(library(fst))
source('R/functions.R')

# bookmarking: encode the selected inputs in the URL (?_inputs_&...) so a
# particular filter/layer state can be shared or bookmarked. The server side
# (see "bookmarking" in server.R) whitelists which inputs are included.
enableBookmarking(store = "url")

# definitions -------------------------------------------------------------

# basemap choices
basemap_choices = c("ESRI Ocean" = "Esri.OceanBasemap",
                    "OpenStreetMap" = "OpenStreetMap.Mapnik",
                    "Black and white" = "Stamen.TonerBackground",
                    "ESRI Imagery" = "Esri.WorldImagery",
                    "Grey" = "Esri.WorldGrayCanvas",
                    "Blank - light" = "CartoDB.PositronNoLabels",
                    "Blank - dark" = "CartoDB.DarkMatterNoLabels")

# define color palette list to choose from
palette_list = c("Default", "Viridis", "Heat", "Jet", "Spectral", "Greys", 
                 "RedBlue", "RedYellowBlue", "Dark", "Paired", "Accent", 
                 "Set1", "Set2")

# define score colors
score_cols = c('definite acoustic' = 'red', 
               'possible acoustic' = 'yellow', 
               'definite visual' = 'darkslategray',
               'possible visual' = 'gray')

platform_cols = c(
  'plane' = '#8B6914',
  'vessel' = 'black',
  'slocum' = 'blue',
  'rpas' = 'purple',
  'buoy' = 'green4'
)

# observation colorby choices
colorby_obs_choices = 
  c('Score' = 'score',
  'Species' = 'species',
  'Calves' = 'calves',
  'Day of year' = 'yday',
  'Year' = 'year',
  'Platform' = 'platform',
  'Platform name' = 'name',
  'Number' = 'number',
  'Latitude' = 'lat',
  'Longitude' = 'lon',
  'Deployment' = 'id',
  'Data source' = 'source')

# track colorby choices
colorby_trk_choices = 
  c('Platform' = 'platform',
    'Year' = 'year',
    'Platform name' = 'name',
    'Deployment' = 'id')

# define visual and acoustic platforms
visual_platforms = c('plane', 'vessel', 'rpas')
acoustic_platforms = c('slocum', 'buoy', 'wave')

# define track point plotting threshold (tracklines are turned off above
# this many points to keep the deployed app stable)
npts = 500000

# maximum number of observation points
nobs = 50000

# define time lag for startup plotting
tlag = 14 # days
cyear = year(Sys.Date()) # current year

# make dcs icons
dcsIcons = iconList(
  slocum = makeIcon("icons/slocum.png", iconWidth = 38, iconHeight = 38),
  wave = makeIcon("icons/wave.png", iconWidth = 35, iconHeight = 30),
  buoy = makeIcon("icons/buoy.png", iconWidth = 44, iconHeight = 34, iconAnchorX = 22, iconAnchorY = 28)
)

# status file
status_file = 'data/processed/status.txt'
index_file = 'status_index.csv'

# graticule intervals
graticule_ints = list(
  data.frame('start' = 0, 'end' = 2, 'interval' = 60),
  data.frame('start' = 3, 'end' = 3, 'interval' = 20),
  data.frame('start' = 4, 'end' = 4, 'interval' = 10),
  data.frame('start' = 5, 'end' = 5, 'interval' = 5),
  data.frame('start' = 6, 'end' = 6, 'interval' = 2),
  data.frame('start' = 7, 'end' = 7, 'interval' = 1),
  data.frame('start' = 8, 'end' = 8, 'interval' = 0.5),
  data.frame('start' = 9, 'end' = 9, 'interval' = 0.25),
  data.frame('start' = 10, 'end' = 15, 'interval' = 0.1)
)

# hidden platforms
hidden_platforms = c('cp_king_air', 'jasco_test', 'jasco-unmanned-sp48')

# data attribution --------------------------------------------------------

# Adds a permanent data attribution line directly above the map tile
# attribution (bottom right), styled the same way. The access date is the
# viewer's local date. This is added in JavaScript via htmlwidgets::onRender()
# rather than leaflet's addControl(), because the legend observer calls
# clearControls(), which would otherwise remove it each time legends redraw.
wm_data_attribution_js = "
function(el, x) {
  var d = new Date();
  var pad = function(n) { return (n < 10 ? '0' : '') + n; };
  var accessed = d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate());

  var WMDataAttribution = L.Control.extend({
    options: { position: 'bottomright' },
    onAdd: function(map) {
      // reuse Leaflet's attribution class so it matches the tile credits
      var div = L.DomUtil.create('div', 'leaflet-control-attribution wm-data-attr');
      div.innerHTML =
        '<a href=\"https://whalemap.org\" target=\"_blank\" rel=\"noopener\">WhaleMap</a>' +
        ' | Use of data requires permission from ' +
        '<a href=\"https://narwc.org\" target=\"_blank\" rel=\"noopener\">NARWC</a>' +
        ' | Accessed ' + accessed;
      L.DomEvent.disableClickPropagation(div);
      return div;
    }
  });

  // Bottom-corner controls stack upward in the order they are added. The tile
  // attribution is created with the map, so this sits directly above it (and
  // below any legends).
  new WMDataAttribution().addTo(this);
}
"

# load static data ---------------------------------------------------------

# read in static map polygons
load('data/processed/tss.rda')
load('data/processed/gis.rda')
load('data/processed/boem.rda')
load('data/processed/spd.rda')

# read in platform names
load('data/processed/names.rda')

# read in password file
load('data/processed/password.rda')

# on-demand fst data access ------------------------------------------------
# tracks and observations are NOT loaded into memory wholesale (neither here
# nor per session). Each query reads only the rows it needs from the fst
# files, so memory use scales with the user's selection rather than with the
# size of the database * number of sessions. The cron job can overwrite the
# fst files at any time; the next query simply reads the new file.

effort_file = 'data/processed/effort.fst'
observations_file = 'data/processed/observations.fst'

# default map extent covering all track data. Only the lat/lon columns are
# read (once, at app startup, shared by all sessions) and then discarded.
local({
  ll = fst::read_fst(effort_file, columns = c('lon', 'lat'))
  track_bounds <<- list(lng_max = max(ll$lon, na.rm = TRUE),
                        lat_min = min(ll$lat, na.rm = TRUE),
                        lng_min = min(ll$lon, na.rm = TRUE),
                        lat_max = max(ll$lat, na.rm = TRUE))
})

# read selected rows (ascending row indices) from an fst file, preserving the
# original row order (track point order matters for plotting). Contiguous
# runs are read directly with from/to; if the selection is very fragmented,
# the enclosing row range is read once and subset instead.
read_fst_rows = function(path, idx, max_runs = 50){
  
  if(length(idx) == 0){
    # zero-row data frame with the correct columns/types
    return(fst::read_fst(path, from = 1, to = 1)[0, , drop = FALSE])
  }
  
  brk = which(diff(idx) != 1)
  starts = idx[c(1, brk + 1)]
  ends = idx[c(brk, length(idx))]
  
  if(length(starts) <= max_runs){
    out = do.call(rbind, Map(function(s, e) fst::read_fst(path, from = s, to = e), 
                             starts, ends))
  } else {
    out = fst::read_fst(path, from = min(idx), to = max(idx))
    out = out[idx - min(idx) + 1, , drop = FALSE]
  }
  
  rownames(out) = NULL
  out
}

# effort/tracks matching the query
read_effort = function(dates, dsource, names, platforms, show_hidden){
  
  # read only the columns needed for filtering
  f = fst::read_fst(effort_file, columns = c('date', 'source', 'name', 'platform'))
  
  keep = f$date %in% dates & 
    f$source %in% dsource & 
    f$name %in% names & 
    f$platform %in% platforms
  
  if(!show_hidden){
    keep = keep & !(f$name %in% hidden_platforms)
  }
  rm(f)
  
  read_fst_rows(effort_file, which(keep))
}

# observations matching the query
read_observations = function(dates, dsource, platforms, names, species, 
                             show_hidden, show_possible_visual){
  
  f = fst::read_fst(observations_file, 
                    columns = c('date', 'source', 'platform', 'name', 'species', 'score'))
  
  keep = f$date %in% dates & 
    f$source %in% dsource & 
    f$platform %in% platforms & 
    f$name %in% names & 
    f$species %in% species
  
  if(!show_hidden){
    keep = keep & !(f$name %in% hidden_platforms)
  }
  if(!show_possible_visual){
    keep = keep & f$score != 'possible visual'
  }
  rm(f)
  
  droplevels(read_fst_rows(observations_file, which(keep)))
}
