# A database lease spans all ASP reports and catalog updates, across Puma,
# recurring jobs and rake. An interrupted process recovers after the deadline.
class AdMaintenanceLease < ApplicationRecord
end
