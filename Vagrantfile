Vagrant.configure("2") do |config|
  # Caja base Debian 12 compatible con VMware Desktop
  config.vm.box = "generic/debian12"

  # Sincronización explícita por rsync para garantizar acceso a /vagrant en VMware
  config.vm.synced_folder ".", "/vagrant", type: "rsync",
    rsync__exclude: [".vagrant/", "capturas/", "screencast/", "auditoria/"]

  config.vm.define "lempAlejandro" do |lemp|
    lemp.vm.hostname = "lempAlejandro"

    # Mapeo de puertos entre el equipo anfitrión y la máquina virtual
    lemp.vm.network "forwarded_port", guest: 80, host: 8080
    lemp.vm.network "forwarded_port", guest: 443, host: 8443

    lemp.vm.provider "vmware_desktop" do |v|
      v.gui = false
      v.memory = "2048"
      v.cpus = 2
      v.linked_clone = false
    end

    # Ejecución secuencial automática con 'vagrant up'
    lemp.vm.provision "lemp", type: "shell", path: "provision/lemp.sh"
    lemp.vm.provision "wordpress", type: "shell", path: "provision/wordpress.sh"
    lemp.vm.provision "https", type: "shell", path: "provision/https.sh"
    lemp.vm.provision "hardening", type: "shell", path: "provision/hardening.sh"
  end
end
