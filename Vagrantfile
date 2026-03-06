# -*- mode: ruby -*-
# vi: set ft=ruby :

Vagrant.configure("2") do |config|
  # Usar Ubuntu 22.04 LTS
  config.vm.box = "ubuntu/jammy64"
  
  # Configuración de recursos
  config.vm.provider "virtualbox" do |vb|
    vb.memory = "2048"
    vb.cpus = 2
    vb.name = "seguridad-soho-test"
  end

  # Red privada para acceder desde el host
  config.vm.network "private_network", ip: "192.168.56.10"
  
  # Redirigir puertos para acceder a la API
  config.vm.network "forwarded_port", guest: 5000, host: 5000  # API (sin SSL)
  config.vm.network "forwarded_port", guest: 443, host: 8443   # API (HTTPS)
  config.vm.network "forwarded_port", guest: 80, host: 8080    # HTTP redirect
  
  # Sincronizar carpeta del proyecto
  config.vm.synced_folder "./proyecto", "/home/vagrant/seguridad-soho"
  
  # Script de aprovisionamiento
  config.vm.provision "shell", path: "bootstrap.sh"
  
  # Mensaje de bienvenida
  config.vm.post_up_message = """
  🎉 Sistema de Seguridad SOHO desplegado!
  
  Accesos:
  - VM: vagrant ssh
  - API: https://192.168.56.10:443 (o https://localhost:8443)
  - Documentación API: https://192.168.56.10/api/docs
  
  Credenciales:
  - Usuario: admin
  - Password: admin123
  
  Comandos útiles:
  $ vagrant ssh
  $ sudo systemctl status seguridad-api
  $ sudo journalctl -u seguridad-api -f
  $ curl -k https://localhost/api/v1/status
  """
end