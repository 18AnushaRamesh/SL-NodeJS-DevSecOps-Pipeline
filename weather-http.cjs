'use strict'
const http = require('node:http')
const { doINeed } = require('./prepared-for-the-weather.js')
const weather = {minTemp: 9, maxTemp: 17, rainFall: 8, chanceRain: 80, cloudCover: 70}
http.createServer((req, res) => {
  res.setHeader('X-Content-Type-Options', 'nosniff')
  res.setHeader('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'")
  res.setHeader('Cache-Control', 'no-store')
  res.setHeader('Content-Type', 'application/json')
  if (req.url !== '/') {
    res.writeHead(404)
    return res.end('{}')
  }
  res.end(JSON.stringify({
    umbrella: doINeed.umbrella(weather),
    jumper: doINeed.jumper(weather),
    water: doINeed.water(weather),
    suncream: doINeed.suncream(weather)
  }))
}).listen(3000, '0.0.0.0')
