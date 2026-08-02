# Demo database seeds for LivestokOS hackathon / local development.
#
# Run:  mix setup   (or mix run apps/livestok_os_core/priv/repo/seeds.exs)
#
# Idempotent — safe to re-run; skips records that already exist.

defmodule LivestokOs.DemoSeeds do
  @moduledoc false

  import Ecto.Query

  alias LivestokOs.Repo
  alias LivestokOs.{Accounts, Billing, Inventory, Reproduction, Support, User}
  alias LivestokOs.AI.{ConfirmedCase, ResearchArticle}
  alias LivestokOs.CarbonLedger
  alias LivestokOs.Infrastructure.{Geofence, RotationEvent}
  alias LivestokOs.Inventory.Cow
  alias LivestokOs.Operations.{Alert, GrazingEvent}
  alias LivestokOs.Satellite.NdviReading
  alias LivestokOs.Telemetry.{CowStateLog, Device, SensorReading}
  alias LivestokOs.ZeroGrazing.{FeedEvent, InhibitorDose}

  @admin_email "admin@livestok.os"
  @owner_email "owner@demo.farm"
  @worker_email "worker@demo.farm"
  @zg_owner_email "owner@zerograzedemo.farm"

  @demo_password "demo123"
  @admin_password "admin123"

  @pasture_farm_name "Rwanda Hills Demo"
  @zero_grazing_farm_name "Nairobi Zero Graze Demo"

  @placeholder_embedding Pgvector.new(List.duplicate(0.05, 1536))

  def run! do
    IO.puts("\n=== LivestokOS demo seeds ===\n")

    admin = ensure_admin()
    pasture_farm = ensure_farm(@pasture_farm_name, :pasture, "Kigali, Rwanda")
    zg_farm = ensure_farm(@zero_grazing_farm_name, :zero_grazing, "Nairobi, Kenya")

    owner = ensure_farm_user(@owner_email, "Demo Farm Owner", "farm_owner", pasture_farm.id)
    worker = ensure_farm_user(@worker_email, "Demo Farm Worker", "farm_worker", pasture_farm.id)
    zg_owner = ensure_farm_user(@zg_owner_email, "Zero Graze Owner", "farm_owner", zg_farm.id)

    pasture_cows = seed_pasture_herd(pasture_farm)
    zg_cows = seed_zero_grazing_herd(zg_farm)

    paddocks = seed_paddocks(pasture_farm)
    seed_ndvi_and_rotations(pasture_farm, paddocks)
    seed_devices_and_telemetry(pasture_farm, pasture_cows, paddocks)
    seed_alerts(pasture_farm, pasture_cows, paddocks)
    seed_reproduction(pasture_farm, pasture_cows)
    seed_zero_grazing_data(zg_farm, zg_cows)
    seed_ai_demo(pasture_farm, pasture_cows, admin)
    seed_agent_audit(pasture_farm, owner)
    seed_carbon_ledger(pasture_farm)
    seed_billing_and_support(pasture_farm, zg_farm, owner, admin)

    print_summary(admin, owner, worker, zg_owner, pasture_farm, zg_farm, pasture_cows, zg_cows)
  end

  # ---------------------------------------------------------------------------
  # Users & farms
  # ---------------------------------------------------------------------------

  defp ensure_admin do
    case Repo.get_by(User, email: @admin_email) do
      %User{} = user ->
        IO.puts("ℹ️  Super admin exists: #{user.email}")
        user

      nil ->
        {:ok, user} =
          Accounts.create_user(%{
            "email" => @admin_email,
            "name" => "Super Admin",
            "password" => @admin_password,
            "role" => "super_admin"
          })

        IO.puts("✅ Super admin: #{user.email}")
        user
    end
  end

  defp ensure_farm_user(email, name, role, farm_id) do
    case Repo.get_by(User, email: email) do
      %User{} = user ->
        if user.farm_id != farm_id do
          user
          |> Ecto.Changeset.change(farm_id: farm_id)
          |> Repo.update!()
        end

        IO.puts("ℹ️  User exists: #{email}")
        user

      nil ->
        {:ok, user} =
          Accounts.create_user_with_farm(
            %{
              "email" => email,
              "name" => name,
              "password" => @demo_password,
              "role" => role
            },
            farm_id
          )

        IO.puts("✅ User: #{email} (#{role})")
        user
    end
  end

  defp ensure_farm(name, grazing_mode, location) do
    case Repo.get_by(LivestokOs.Inventory.Farm, name: name) do
      %{} = farm ->
        IO.puts("ℹ️  Farm exists: #{name}")
        farm

      nil ->
        {:ok, farm} =
          Inventory.create_farm(%{
            name: name,
            grazing_mode: grazing_mode,
            location: location,
            ndvi_alert_threshold: 0.35
          })

        IO.puts("✅ Farm: #{name}")
        farm
    end
  end

  # ---------------------------------------------------------------------------
  # Herds
  # ---------------------------------------------------------------------------

  defp seed_pasture_herd(farm) do
    specs = [
      %{
        tag_id: "A412",
        name: "Willow",
        breed: "Angus",
        sex: :female,
        status: "watch",
        birth_date: ~D[2022-01-12],
        current_state: "grazing",
        health_score: 58.0
      },
      %{
        tag_id: "B203",
        name: "Marigold",
        breed: "Hereford",
        sex: :female,
        status: "watch",
        birth_date: ~D[2020-09-04],
        current_state: "resting",
        health_score: 74.0
      },
      %{
        tag_id: "C118",
        name: "Juno",
        breed: "Jersey",
        sex: :female,
        status: "active",
        birth_date: ~D[2023-03-18],
        current_state: "grazing",
        health_score: 94.0
      },
      %{
        tag_id: "D045",
        name: "Rowan",
        breed: "Angus",
        sex: :female,
        status: "watch",
        birth_date: ~D[2021-05-30],
        current_state: "ruminating",
        health_score: 81.0
      },
      %{
        tag_id: "COW-DEMO-001",
        name: "Imena",
        breed: "Ankole",
        sex: :female,
        status: "active",
        birth_date: ~D[2021-03-15],
        current_state: "grazing",
        health_score: 92.0
      },
      %{
        tag_id: "COW-DEMO-002",
        name: "Umutoni",
        breed: "Holstein",
        sex: :female,
        status: "active",
        birth_date: ~D[2020-08-01],
        current_state: "ruminating",
        health_score: 88.0
      },
      %{
        tag_id: "COW-DEMO-003",
        name: "Keza",
        breed: "Jersey",
        sex: :female,
        status: "active",
        birth_date: ~D[2022-01-20],
        current_state: "idle",
        health_score: 95.0
      },
      %{
        tag_id: "COW-DEMO-004",
        name: "Muhizi",
        breed: "Ankole",
        sex: :male,
        status: "active",
        birth_date: ~D[2019-11-10],
        current_state: "grazing",
        health_score: 90.0
      },
      %{
        tag_id: "COW-DEMO-005",
        name: "Amahoro",
        breed: "Holstein",
        sex: :female,
        status: "watch",
        birth_date: ~D[2020-05-22],
        current_state: "resting",
        health_score: 76.0
      },
      %{
        tag_id: "COW-DEMO-006",
        name: "Inka",
        breed: "Ankole",
        sex: :female,
        status: "active",
        birth_date: ~D[2023-06-01],
        current_state: "grazing",
        health_score: 97.0
      },
      %{
        tag_id: "E210",
        name: "Nyota",
        breed: "Boran",
        sex: :female,
        status: "active",
        birth_date: ~D[2022-11-02],
        current_state: "grazing",
        health_score: 89.0
      },
      %{
        tag_id: "F077",
        name: "Zuri",
        breed: "Sahiwal",
        sex: :female,
        status: "active",
        birth_date: ~D[2021-08-19],
        current_state: "idle",
        health_score: 91.0
      }
    ]

    Enum.map(specs, &ensure_cow(farm.id, &1))
  end

  defp seed_zero_grazing_herd(farm) do
    specs = [
      %{
        tag_id: "COW-ZG-001",
        name: "Baraka",
        breed: "Holstein",
        sex: :female,
        status: "active",
        birth_date: ~D[2020-02-14],
        current_state: "ruminating",
        health_score: 91.0
      },
      %{
        tag_id: "COW-ZG-002",
        name: "Neema",
        breed: "Jersey",
        sex: :female,
        status: "active",
        birth_date: ~D[2021-07-08],
        current_state: "idle",
        health_score: 89.0
      },
      %{
        tag_id: "COW-ZG-003",
        name: "Tumaini",
        breed: "Holstein",
        sex: :female,
        status: "active",
        birth_date: ~D[2019-12-30],
        current_state: "resting",
        health_score: 85.0
      }
    ]

    Enum.map(specs, &ensure_cow(farm.id, &1))
  end

  defp ensure_cow(farm_id, attrs) do
    case Repo.get_by(Cow, tag_id: attrs.tag_id) do
      %Cow{} = cow ->
        cow

      nil ->
        {:ok, cow} = Inventory.create_cow(Map.put(attrs, :farm_id, farm_id))
        cow
    end
  end

  # ---------------------------------------------------------------------------
  # Paddocks & satellite
  # ---------------------------------------------------------------------------

  # Farm centre near Kigali — polygons are large enough for Google satellite zoom.
  @farm_center {-1.9441, 30.0619}

  defp seed_paddocks(farm) do
    {clat, clng} = @farm_center

    specs = [
      {"North Ridge", rect_poly(clat, clng, 0.004, 0.011, -0.012, -0.002), 0.58, 2},
      {"East Slope", rect_poly(clat, clng, 0.004, 0.011, 0.0, 0.010), 0.74, 21},
      {"South Flat", rect_poly(clat, clng, -0.006, 0.002, -0.012, 0.0), 0.62, 6},
      {"West Gully", rect_poly(clat, clng, -0.014, -0.008, -0.012, -0.004), 0.41, 12},
      {"River Bend", rect_poly(clat, clng, -0.006, 0.002, 0.002, 0.011), 0.68, 9},
      {"Acacia Block", rect_poly(clat, clng, -0.014, -0.008, -0.002, 0.008), 0.51, 15}
    ]

    Enum.map(specs, fn {name, coordinates, _ndvi, _rest} ->
      case Repo.get_by(Geofence, name: name, farm_id: farm.id) do
        %Geofence{} = g ->
          g

        nil ->
          {:ok, g} =
            %Geofence{}
            |> Geofence.changeset(%{
              name: name,
              enforcement_scope: "keep_in",
              geometry: %{
                "type" => "polygon",
                "coordinates" => coordinates
              },
              is_active: true,
              description: "Demo paddock for rotation planning and live tracking",
              farm_id: farm.id,
              soil_classification: "volcanic",
              soil_type_factor: 1.1
            })
            |> Repo.insert()

          g
      end
    end)
  end

  # Polygon rings use [lng, lat] pairs (GeoJSON order).
  defp rect_poly(clat, clng, d_lat_min, d_lat_max, d_lng_min, d_lng_max) do
    [
      [clng + d_lng_min, clat + d_lat_max],
      [clng + d_lng_max, clat + d_lat_max],
      [clng + d_lng_max, clat + d_lat_min],
      [clng + d_lng_min, clat + d_lat_min],
      [clng + d_lng_min, clat + d_lat_max]
    ]
  end

  defp paddock_center(%Geofence{geometry: %{"type" => "polygon", "coordinates" => coords}})
       when is_list(coords) and coords != [] do
    pts = Enum.take(coords, max(length(coords) - 1, 1))
    lngs = Enum.map(pts, &List.first/1)
    lats = Enum.map(pts, &List.last/1)
    {Enum.sum(lats) / length(lats), Enum.sum(lngs) / length(lngs)}
  end

  defp paddock_center(%Geofence{geometry: %{"center_lat" => lat, "center_lng" => lng}}) do
    {lat, lng}
  end

  defp paddock_center(_), do: @farm_center

  defp seed_ndvi_and_rotations(farm, paddocks) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    ndvi_by_name = %{
      "North Ridge" => {0.58, 2},
      "East Slope" => {0.74, 21},
      "South Flat" => {0.62, 6},
      "West Gully" => {0.41, 12},
      "River Bend" => {0.68, 9},
      "Acacia Block" => {0.51, 15}
    }

    for paddock <- paddocks do
      {score, days_ago} = Map.get(ndvi_by_name, paddock.name, {0.55, 3})

      exists? =
        from(r in NdviReading, where: r.paddock_id == ^paddock.id, limit: 1)
        |> Repo.exists?()

      unless exists? do
        captured_at = DateTime.add(now, -days_ago * 86_400, :second)

        %NdviReading{}
        |> NdviReading.changeset(%{
          paddock_id: paddock.id,
          farm_id: farm.id,
          captured_at: captured_at,
          ndvi_score: score,
          is_stale: false
        })
        |> Repo.insert!()
      end
    end

    north = Enum.find(paddocks, &(&1.name == "North Ridge")) || List.first(paddocks)
    {clat, clng} = paddock_center(north)

    unless rotation_exists?(farm.id) do
      ts = DateTime.add(now, -5 * 86_400, :second)

      %RotationEvent{}
      |> RotationEvent.changeset(%{
        paddock_id: north.id,
        farm_id: farm.id,
        occurred_at: ts,
        centroid_lat: clat,
        centroid_lng: clng
      })
      |> Repo.insert!()
    end

    IO.puts("✅ NDVI readings + rotation events (#{length(paddocks)} paddocks)")
  end

  defp rotation_exists?(farm_id) do
    from(r in RotationEvent, where: r.farm_id == ^farm_id, limit: 1) |> Repo.exists?()
  end

  # ---------------------------------------------------------------------------
  # Devices & telemetry
  # ---------------------------------------------------------------------------

  defp seed_devices_and_telemetry(farm, cows, paddocks) do
    grazed =
      Enum.filter(paddocks, &(&1.name in ["North Ridge", "South Flat", "River Bend", "Acacia Block"]))
      |> case do
        [] -> paddocks
        list -> list
      end

    Enum.with_index(cows, 1)
    |> Enum.each(fn {cow, idx} ->
      serial = "NT-#{String.pad_leading(Integer.to_string(1000 + idx), 4, "0")}"
      paddock = Enum.at(grazed, rem(idx - 1, length(grazed)))
      {plat, plng} = paddock_center(paddock)

      device =
        case Repo.get_by(Device, serial: serial) do
          %Device{} = d ->
            d

          nil ->
            {:ok, d} =
              %Device{}
              |> Device.changeset(%{
                serial: serial,
                hardware_type: "collar",
                firmware_version: "2.7.0",
                status: "online",
                last_seen_at: DateTime.utc_now() |> DateTime.truncate(:second),
                cow_id: cow.id,
                farm_id: farm.id,
                codec: "gps_collar_v1",
                metadata: %{"demo" => true, "battery_level" => 40 + rem(idx * 17, 55)}
              })
              |> Repo.insert()

            d
        end

      seed_sensor_readings(farm, cow, device, to_string(paddock.id), plat, plng)
      seed_state_logs(farm, cow)
    end)

    # Farm gateway (unbound)
    case Repo.get_by(Device, serial: "GW-DEMO-01") do
      %Device{} ->
        :ok

      nil ->
        %Device{}
        |> Device.changeset(%{
          serial: "GW-DEMO-01",
          hardware_type: "gateway",
          firmware_version: "5.1.4",
          status: "online",
          last_seen_at: DateTime.utc_now() |> DateTime.truncate(:second),
          farm_id: farm.id,
          metadata: %{"demo" => true, "battery_level" => 100}
        })
        |> Repo.insert!()
    end

    IO.puts("✅ Collar devices, GPS readings, gateway, state logs")
  end

  defp seed_sensor_readings(farm, cow, device, zone_id, plat, plng) do
    exists? =
      from(r in SensorReading, where: r.device_id == ^device.id, limit: 1)
      |> Repo.exists?()

    if exists? do
      :ok
    else
      now = DateTime.utc_now() |> DateTime.truncate(:second)

      for hours_ago <- [0, 2, 6, 12, 24] do
        ts = DateTime.add(now, -hours_ago * 3600, :second)
        {lat, lng} = jitter_coords(plat, plng)

        %SensorReading{}
        |> SensorReading.changeset(%{
          timestamp: ts,
          latitude: lat,
          longitude: lng,
          activity: Enum.random(["low", "moderate", "high"]),
          behavior_label: Enum.random(["grazing", "ruminating", "idle", "resting"]),
          behavior_confidence: 0.85,
          speed_mps: 0.4,
          battery_level: 40.0 + rem(cow.id * 7, 55),
          source: "collar",
          zone_id: zone_id,
          cow_id: cow.id,
          device_id: device.id,
          farm_id: farm.id,
          data: %{"demo" => true}
        })
        |> Repo.insert!()
      end
    end
  end

  defp seed_state_logs(farm, cow) do
    exists? =
      from(l in CowStateLog, where: l.cow_id == ^cow.id, limit: 1)
      |> Repo.exists?()

    if exists? do
      :ok
    else
      now = DateTime.utc_now() |> DateTime.truncate(:second)
      transitions = [{"unknown", "grazing"}, {"grazing", "ruminating"}, {"ruminating", "idle"}]

      Enum.with_index(transitions, 1)
      |> Enum.each(fn {{from, to}, idx} ->
        %CowStateLog{}
        |> CowStateLog.changeset(%{
          from_state: from,
          to_state: to,
          occurred_at: DateTime.add(now, -idx * 7200, :second),
          cow_id: cow.id,
          farm_id: farm.id,
          metadata: %{"demo" => true}
        })
        |> Repo.insert!()
      end)
    end
  end

  defp jitter_coords(lat, lng) do
    {lat + :rand.uniform() * 0.003 - 0.0015, lng + :rand.uniform() * 0.003 - 0.0015}
  end

  # ---------------------------------------------------------------------------
  # Alerts & grazing
  # ---------------------------------------------------------------------------

  defp seed_alerts(farm, cows, paddocks) do
    unless alert_demo_exists?(farm.id) do
      willow = Enum.find(cows, &(&1.tag_id == "A412")) || List.first(cows)
      marigold = Enum.find(cows, &(&1.tag_id == "B203")) || List.first(cows)
      amahoro = Enum.find(cows, &(&1.tag_id == "COW-DEMO-005")) || List.first(cows)
      north = Enum.find(paddocks, &(&1.name == "North Ridge"))
      east = Enum.find(paddocks, &(&1.name == "East Slope"))
      south = Enum.find(paddocks, &(&1.name == "South Flat"))

      alerts = [
        %{
          type: "geofence_breach",
          message:
            "Willow (##{willow.tag_id}) left #{(north && north.name) || "North Ridge"} 6 min ago near the road boundary.",
          is_resolved: false,
          severity: "critical",
          priority: "high",
          farm_id: farm.id,
          cow_id: willow.id
        },
        %{
          type: "calving_imminent",
          message:
            "Marigold (##{marigold.tag_id}) behavior + temperature pattern indicates calving within 4 hours.",
          is_resolved: false,
          severity: "warning",
          priority: "high",
          farm_id: farm.id,
          cow_id: marigold.id
        },
        %{
          type: "heat_stress",
          message:
            "Herd core temp trending high on #{(south && south.name) || "South Flat"}. Consider shade rotation.",
          is_resolved: false,
          severity: "warning",
          priority: "medium",
          farm_id: farm.id,
          cow_id: nil
        },
        %{
          type: "device_battery_low",
          message: "Necktag on Rowan reporting low battery — swap during next handling.",
          is_resolved: false,
          severity: "info",
          priority: "low",
          farm_id: farm.id,
          cow_id: (Enum.find(cows, &(&1.tag_id == "D045")) || List.first(cows)).id
        },
        %{
          type: "grazing_recommendation",
          message:
            "#{(east && east.name) || "East Slope"} NDVI recovered to 0.74 after 21 days rest — ready for rotation.",
          is_resolved: false,
          severity: "info",
          priority: "medium",
          farm_id: farm.id,
          cow_id: nil
        },
        %{
          type: "estrus_proxy",
          message: "Amahoro shows elevated activity — possible heat. Worth a visual check today.",
          is_resolved: false,
          severity: "warning",
          priority: "high",
          farm_id: farm.id,
          cow_id: amahoro.id
        }
      ]

      Enum.each(alerts, fn attrs ->
        %Alert{} |> Alert.changeset(attrs) |> Repo.insert!()
      end)

      now = DateTime.utc_now() |> DateTime.truncate(:second)
      paddock_a = north || List.first(paddocks)
      paddock_b = east || Enum.at(paddocks, 1) || paddock_a

      %GrazingEvent{}
      |> GrazingEvent.changeset(%{
        cow_id: willow.id,
        farm_id: farm.id,
        zone_id: to_string(paddock_a.id),
        entered_at: DateTime.add(now, -6 * 3600, :second),
        left_at: now
      })
      |> Repo.insert!()

      %GrazingEvent{}
      |> GrazingEvent.changeset(%{
        cow_id: amahoro.id,
        farm_id: farm.id,
        zone_id: to_string(paddock_b.id),
        entered_at: DateTime.add(now, -12 * 3600, :second),
        left_at: DateTime.add(now, -2 * 3600, :second)
      })
      |> Repo.insert!()
    end

    IO.puts("✅ Alerts + grazing events")
  end

  defp alert_demo_exists?(farm_id) do
    from(a in Alert,
      where: a.farm_id == ^farm_id and a.type == "grazing_recommendation",
      limit: 1
    )
    |> Repo.exists?()
  end

  # ---------------------------------------------------------------------------
  # Reproduction
  # ---------------------------------------------------------------------------

  defp seed_reproduction(farm, cows) do
    imena = Enum.find(cows, &(&1.tag_id == "COW-DEMO-001"))
    keza = Enum.find(cows, &(&1.tag_id == "COW-DEMO-003"))

    unless breeding_exists?(imena.id) do
      {:ok, breeding} =
        Reproduction.create_breeding_record(%{
          cow_id: imena.id,
          farm_id: farm.id,
          insemination_date: Date.add(Date.utc_today(), -120),
          method: :ai,
          sire_reference: "BULL-REF-4421",
          outcome: :confirmed_pregnant,
          confirmed_at: DateTime.utc_now() |> DateTime.truncate(:second)
        })

      {:ok, _gestation} = Reproduction.create_gestation(breeding)
    end

    unless lactation_exists?(keza.id) do
      Reproduction.create_lactation_record(%{
        cow_id: keza.id,
        farm_id: farm.id,
        milking_date: Date.add(Date.utc_today(), -1),
        yield_liters: 18.5,
        fat_pct: 4.2,
        protein_pct: 3.5,
        source: "manual"
      })
    end

    IO.puts("✅ Breeding, gestation, lactation records")
  end

  defp breeding_exists?(cow_id) do
    from(b in LivestokOs.Reproduction.BreedingRecord, where: b.cow_id == ^cow_id, limit: 1)
    |> Repo.exists?()
  end

  defp lactation_exists?(cow_id) do
    from(l in LivestokOs.Reproduction.LactationRecord, where: l.cow_id == ^cow_id, limit: 1)
    |> Repo.exists?()
  end

  defp feed_event_exists?(cow_id) do
    from(f in FeedEvent, where: f.cow_id == ^cow_id, limit: 1) |> Repo.exists?()
  end

  # ---------------------------------------------------------------------------
  # Zero grazing
  # ---------------------------------------------------------------------------

  defp seed_zero_grazing_data(farm, cows) do
    baraka = Enum.find(cows, &(&1.tag_id == "COW-ZG-001"))

    unless feed_event_exists?(baraka.id) do
      now = DateTime.utc_now() |> DateTime.truncate(:second)

      %FeedEvent{}
      |> FeedEvent.changeset(%{
        cow_id: baraka.id,
        farm_id: farm.id,
        feed_type: "TMR",
        quantity_kg: 22.0,
        dry_matter_pct: 48.0,
        protein_pct: 16.5,
        inhibitor_added: true,
        fed_at: DateTime.add(now, -4 * 3600, :second),
        notes: "Morning ration with methane inhibitor"
      })
      |> Repo.insert!()

      %InhibitorDose{}
      |> InhibitorDose.changeset(%{
        cow_id: baraka.id,
        inhibitor_type: "3-NOP",
        dose_mg: 150.0,
        administered_at: DateTime.add(now, -4 * 3600, :second),
        effectiveness_pct: 28.0,
        notes: "Feed robot auto-dose"
      })
      |> Repo.insert!()
    end

    IO.puts("✅ Zero-grazing feed + inhibitor doses")
  end

  # ---------------------------------------------------------------------------
  # AI oversight demo
  # ---------------------------------------------------------------------------

  defp seed_ai_demo(farm, cows, admin) do
    unless research_exists?() do
      articles = [
        %{
          title: "Mastitis detection in pasture-based dairy herds",
          authors: "Nguyen et al.",
          source: "Vet Journal Demo",
          url: "https://example.com/mastitis-pasture",
          published_date: ~D[2024-06-01],
          abstract_summary:
            "Early mastitis signs include reduced rumination, elevated activity at milking, and udder sensitivity. Physical exam confirms diagnosis.",
          embedding: @placeholder_embedding
        },
        %{
          title: "Heat stress mitigation for tropical cattle",
          authors: "Kamau & Osei",
          source: "Livestock Climate Review",
          url: "https://example.com/heat-stress",
          published_date: ~D[2023-11-15],
          abstract_summary:
            "Shade, water access, and rotation timing reduce heat stress. Monitor respiration rate and drooling during hot afternoons.",
          embedding: @placeholder_embedding
        }
      ]

      Enum.each(articles, fn attrs ->
        %ResearchArticle{} |> ResearchArticle.changeset(attrs) |> Repo.insert!()
      end)
    end

    amahoro = Enum.find(cows, &(&1.tag_id == "COW-DEMO-005"))

    unless confirmed_case_exists?(farm.id) do
      %ConfirmedCase{}
      |> ConfirmedCase.changeset(%{
        farm_id: farm.id,
        cow_id: amahoro.id,
        situation_summary:
          "Cow off feed for 24h with reduced activity but normal temperature. Similar case last season after paddock change.",
        case_history_snapshot: %{
          "feed_events" => 0,
          "recent_states" => ["resting", "idle"],
          "demo" => true
        },
        assistant_answer:
          "We saw this pattern before when grass quality dropped after rotation. Log appetite, check rumen fill, and call the vet if she skips a second meal.",
        situation_embedding: @placeholder_embedding,
        confirmed_at: DateTime.utc_now() |> DateTime.truncate(:second),
        confirmed_by_user_id: admin.id
      })
      |> Repo.insert!()
    end

    IO.puts("✅ AI research corpus + confirmed case memory")
  end

  defp seed_agent_audit(farm, owner) do
    unless agent_actions_table?() do
      IO.puts("ℹ️  Skipping agent audit seeds (run mix ecto.migrate for agent_actions)")
    else
      already? =
        case Repo.query(
               "SELECT 1 FROM agent_actions WHERE farm_id = $1 AND conversation_id = $2 LIMIT 1",
               [farm.id, "seed-demo"]
             ) do
          {:ok, %{num_rows: n}} when n > 0 -> true
          _ -> false
        end

      unless already? do
        now = DateTime.utc_now() |> DateTime.truncate(:second)

        Repo.insert_all("agent_actions", [
          %{
            conversation_id: "seed-demo",
            farm_id: farm.id,
            user_id: owner.id,
            tool_name: "list_alerts",
            tier: "read",
            arguments: %{},
            result: %{"count" => 4},
            status: "ok",
            inserted_at: DateTime.add(now, -3600, :second),
            updated_at: DateTime.add(now, -3600, :second)
          },
          %{
            conversation_id: "seed-demo",
            farm_id: farm.id,
            user_id: owner.id,
            tool_name: "rotate_paddock",
            tier: "write",
            arguments: %{"from" => "North Ridge", "to" => "East Slope"},
            result: %{"ok" => true},
            status: "ok",
            inserted_at: DateTime.add(now, -1800, :second),
            updated_at: DateTime.add(now, -1800, :second)
          },
          %{
            conversation_id: "seed-demo",
            farm_id: farm.id,
            user_id: owner.id,
            tool_name: "retire_device",
            tier: "destructive",
            arguments: %{"serial" => "NT-0187", "reason" => "sold"},
            result: %{"error" => "device not found"},
            status: "error",
            inserted_at: DateTime.add(now, -900, :second),
            updated_at: DateTime.add(now, -900, :second)
          }
        ])
      end

      IO.puts("✅ Agent audit trail samples")
    end
  end

  defp agent_actions_table? do
    case Repo.query(
           "SELECT 1 FROM information_schema.tables WHERE table_name = 'agent_actions' LIMIT 1",
           []
         ) do
      {:ok, %{num_rows: n}} when n > 0 -> true
      _ -> false
    end
  end

  defp research_exists? do
    from(a in ResearchArticle, limit: 1) |> Repo.exists?()
  end

  defp confirmed_case_exists?(farm_id) do
    from(c in ConfirmedCase,
      where: c.farm_id == ^farm_id and not is_nil(c.confirmed_at),
      limit: 1
    )
    |> Repo.exists?()
  end

  # ---------------------------------------------------------------------------
  # Carbon ledger (admin)
  # ---------------------------------------------------------------------------

  defp seed_carbon_ledger(farm) do
    case CarbonLedger.verify_chain(farm.id) do
      {:ok, :empty_chain} ->
        for i <- 1..3 do
          CarbonLedger.append(farm.id, %{
            record_type: "demo_sequestration",
            record_id: i,
            content_hash: CarbonLedger.content_hash(%{demo: true, seq: i, farm_id: farm.id})
          })
        end

        IO.puts("✅ Carbon ledger entries")

      _ ->
        IO.puts("ℹ️  Carbon ledger already seeded")
    end
  end

  # ---------------------------------------------------------------------------
  # Billing & support (admin portal)
  # ---------------------------------------------------------------------------

  defp seed_billing_and_support(pasture_farm, zg_farm, owner, admin) do
    Billing.ensure_default_plans!()

    pasture_account =
      Billing.upsert_account_for_farm!(pasture_farm.id, %{
        plan_key: "growth",
        status: "active",
        billing_email: owner.email,
        mrr_cents: 14_900
      })

    zg_account =
      Billing.upsert_account_for_farm!(zg_farm.id, %{
        plan_key: "starter",
        status: "trialing",
        billing_email: "owner@zerograzedemo.farm",
        mrr_cents: 4900
      })

    seed_invoice_if_missing(pasture_account.id, "INV-1001", "paid", 14_900)
    seed_invoice_if_missing(pasture_account.id, "INV-1002", "open", 14_900)
    seed_invoice_if_missing(zg_account.id, "INV-1003", "open", 4900)

    unless support_ticket_exists?("TKT-1001") do
      Support.create_ticket!(
        %{
          farm_id: pasture_farm.id,
          created_by_user_id: owner.id,
          subject: "Collar GPS drift on North Ridge paddock",
          status: "open",
          priority: "high",
          category: "devices",
          author_user_id: owner.id
        },
        "Willow's collar shows her outside the fence but she is visually inside. Can you check geofence calibration?"
      )

      ticket =
        Support.create_ticket!(
          %{
            farm_id: zg_farm.id,
            created_by_user_id: owner.id,
            subject: "Need help exporting monthly feed reports",
            status: "pending",
            priority: "normal",
            category: "billing",
            assigned_to_user_id: admin.id,
            author_user_id: owner.id
          },
          "We need CSV export for TMR and inhibitor doses for the last 30 days."
        )

      Support.add_message!(ticket.id, admin.id, "Thanks — we are preparing a feed ledger export for zero-grazing farms.", false)
    end

    IO.puts("✅ Billing accounts, invoices, support tickets")
  end

  defp seed_invoice_if_missing(account_id, number, status, amount_cents) do
    import Ecto.Query
    alias LivestokOs.Billing.Invoice

    if Repo.exists?(from(i in Invoice, where: i.number == ^number)) do
      :ok
    else
      now = DateTime.utc_now() |> DateTime.truncate(:second)

      Billing.create_invoice!(account_id, %{
        number: number,
        status: status,
        amount_due_cents: amount_cents,
        amount_paid_cents: if(status == "paid", do: amount_cents, else: 0),
        period_start: DateTime.add(now, -30, :day),
        period_end: now,
        paid_at: if(status == "paid", do: now, else: nil)
      })
    end
  end

  defp support_ticket_exists?(public_number) do
    import Ecto.Query
    alias LivestokOs.Support.Ticket

    Repo.exists?(from(t in Ticket, where: t.public_number == ^public_number))
  end

  # ---------------------------------------------------------------------------
  # Summary
  # ---------------------------------------------------------------------------

  defp print_summary(admin, owner, worker, zg_owner, pasture_farm, zg_farm, pasture_cows, zg_cows) do
    IO.puts("""

    === Demo ready ===

    ADMIN APP (super_admin):
      Email:    #{admin.email}
      Password: #{@admin_password}

    FARM APP — pasture demo (#{pasture_farm.name}):
      Owner:    #{owner.email}  / #{@demo_password}
      Worker:   #{worker.email} / #{@demo_password}
      Cows:     #{length(pasture_cows)} (incl. Willow A412, Marigold B203)
      Paddocks: 6 named polygons near Kigali (Google Maps ready)
      Alerts:   open inbox demo (geofence, calving, heat, grazing)

    FARM APP — zero grazing (#{zg_farm.name}):
      Owner:    #{zg_owner.email} / #{@demo_password}
      Cows:     #{length(zg_cows)} tagged COW-ZG-001 … 003

    Vet consult: pick Willow, Imena or Amahoro — they have history + case memory.
    Map: set VITE_GOOGLE_MAPS_API_KEY in herd-oracle-nexus/.env.local
    """)
  end
end

:rand.seed(:exsss, {System.system_time(:millisecond), 0, 0})
LivestokOs.DemoSeeds.run!()
