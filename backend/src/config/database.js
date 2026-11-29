const mongoose = require('mongoose');
const { loadSecret } = require('./secrets');

const connectDB = async () => {
  try {

    const jwtSecret = loadSecret('JWT_SECRET');
    if (jwtSecret) process.env.JWT_SECRET = jwtSecret;

    // option A: local development
    if (process.env.MONGODB_URI) {
      await mongoose.connect(process.env.MONGODB_URI);

      // option B : container mode. Build the connection from separate pieces.
    } else {
      const host = process.env.DB_HOST;
      const port = process.env.DB_PORT || 27017;
      const name = process.env.DB_NAME;

      await mongoose.connect(`mongodb://${host}:${port}/${name}`, {
        user: process.env.DB_USER,
        pass: loadSecret('DB_PASSWORD'),
        authSource: process.env.DB_AUTH_SOURCE || 'admin'
      });
    }
    console.log('MongoDB connected');
  } catch (error) {
    console.error('MongoDB connection failed:', error.message);
    process.exit(1);
  }
};

module.exports = connectDB;DB;