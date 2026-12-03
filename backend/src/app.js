require('dotenv').config();
const express = require('express');
const cors = require('cors');
const app = express();

// allows only angular app (port 4200) to call the API
app.use(cors({ origin: process.env.CORS_ORIGIN || 'http://localhost:4200' }));
// read the request body as JSON that frontend sends
app.use(express.json());

app.get('/health', (req, res) => res.json({ status: 'ok' }));
// routes
app.use('/api/auth', require('./routes/auth_routes'));
app.use('/api/orders', require('./routes/order_routes'));
app.use('/api/courier', require('./routes/courier_routes'));
module.exports = app;

