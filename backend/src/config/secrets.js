const fs = require('fs');

// Reads VAR from VAR_FILE if set, else from VAR itself.
const loadSecret = (name) => {
    const file = process.env[`${name}_FILE`];
    if (file) {
        try {
            return fs.readFileSync(file, 'utf8').trim();
        } catch (err) {
            console.error(`Cannot read secret file for ${name}:`, err.message);
            process.exit(1);
        }
    }
    return process.env[name];
};

module.exports = { loadSecret };