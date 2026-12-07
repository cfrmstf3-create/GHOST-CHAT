module.exports = {
  apps: [
    {
      name: 'ghost-chat-iyzico-backend',
      script: 'server.js',
      instances: 'max',      // Maximum number of instances based on CPU cores
      exec_mode: 'cluster',  // Enable clustering for load balancing
      max_memory_restart: '512M', // Restart if memory exceeds 512MB
      env: {
        // Development environment
        NODE_ENV: 'development',
        PORT: 3000
      },
      env_production: {
        // Production environment
        NODE_ENV: 'production',
        PORT: process.env.PORT || 3000
      }
    }
  ]
};