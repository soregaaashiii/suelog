require 'pg'
require 'active_model'
require 'logger'
module Rails
  def self.logger = @logger ||= Logger.new($stdout)
end
require File.join(Dir.pwd, 'app/services/seo_snapshot_lock_recovery')
socket=ARGV.fetch(0)
raise 'disposable database required' unless socket.start_with?('/tmp/suelog-seo-recovery.')
def connect(socket) = PG.connect(host:socket,port:55441,dbname:'postgres',user:'suelog_test')
class RecoveryProbe
  def initialize(connection, short: false) = (@connection,@short = connection,short)
  def select_all(sql)
    sql=sql.sub("INTERVAL '15 minutes'", "INTERVAL '0 seconds'") if @short
    @connection.exec(sql).to_a
  end
end
control=connect(socket)
normal=RecoveryProbe.new(control)
expired=RecoveryProbe.new(control,short:true)
owner=connect(socket)
owner.exec('SELECT pg_advisory_lock(774239105)')
owner.exec('BEGIN READ ONLY');owner.exec('SELECT 1')
raise 'fresh owner terminated' unless SeoSnapshotLockRecovery.recover(normal)==0
raise 'idle stale owner not terminated' unless SeoSnapshotLockRecovery.recover(expired)==1
owner.close
plain=connect(socket);plain.exec('SELECT pg_advisory_lock(774239105)')
raise 'nontransaction idle owner terminated' unless SeoSnapshotLockRecovery.recover(expired)==0
plain.close
unrelated=connect(socket);unrelated.exec('BEGIN READ ONLY');unrelated.exec('SELECT 1')
raise 'unrelated idle transaction terminated' unless SeoSnapshotLockRecovery.recover(expired)==0
unrelated.exec('ROLLBACK');unrelated.close
active=connect(socket);active.exec('SELECT pg_advisory_lock(774239105)');active.exec('BEGIN READ ONLY')
worker=Thread.new { active.exec('SELECT pg_sleep(2)') }
sleep 0.1
raise 'active query terminated' unless SeoSnapshotLockRecovery.recover(expired)==0
worker.value;active.exec('ROLLBACK');active.close
control.close
puts 'PASS: fresh owner, active query, unrelated transaction and idle session protected; only simulated expired SEO owner recovered'
