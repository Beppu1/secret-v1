local catalog = require("../src/shared/Furniture/FurniCatalog")
for _, id in catalog.OrderedIds do
	local d = assert(catalog.get(id))
	print(table.concat({id,catalog.getSpriteId(d),d.category,d.width,d.length,table.concat(d.allowedDirs,","),d.stateCount,d.interactionType,table.concat(d.tintRGB or {},",")}, "\t"))
end
