// Puente de desarrollo. El SDK de Firebase CLI conserva el inicio de sesión.
// Solo se admiten las operaciones de Camello en el proyecto configurado.
const fs = require('node:fs');
const project = process.env.CAMELLO_FIRESTORE_PROJECT;
const root = 'projects/' + project + '/databases/(default)/documents';
const lib = name => require('firebase-tools/lib/' + name);

async function run(input) {
  if (!/^camello-[a-z0-9-]{2,22}$/.test(project)) throw Error();
  const options = {project};
  const auth = lib('auth');
  auth.setActiveAccount(options, auth.getGlobalDefaultAccount());
  await lib('requireAuth').requireAuth(options);
  const api = new (lib('apiv2').Client)({urlPrefix: 'https://firestore.googleapis.com', apiVersion: 'v1'});
  const silent = {skipLog:{reqBody:true,resBody:true}};
  const path = '/' + root;
  const {action,uid,data} = input;
  if (!/^[0-9a-f]{64}$/.test(uid)) throw Error();
  const profile = root + '/members/' + uid;
  const fields = obj => Object.fromEntries(Object.entries(obj).map(([k,v])=>[k,{stringValue:v}]));
  const create = (name, obj) => ({update:{name,fields:fields(obj)},currentDocument:{exists:false}});
  switch (action) {
    case 'register':
      if (!/^[0-9a-f]{64}$/.test(data.digest)) throw Error();
      await api.post(path+':commit', {writes:[
        create(profile,{email:data.email, name:data.name, profession:data.profession, verifier:data.verifier, registeredAt:new Date().toISOString()}),
        create(root+'/documentsByHash/'+data.digest,{uid})
      ]},silent);
      return {};
    case 'login': {
      const doc = (await api.get('/'+profile,silent)).body;
      return Object.fromEntries(Object.entries(doc.fields).map(([k,v])=>[k,k==='saved'?(v.arrayValue?.values||[]).map(x=>x.stringValue):v.stringValue]));
    }
    case 'bookmark': {
      if (!/^[0-9a-f]{24}$/.test(data.id)) throw Error();
      const op = data.save ? 'appendMissingElements' : 'removeAllFromArray';
      await api.post(path+':commit',{writes:[{
        transform:{document:profile,fieldTransforms:[{fieldPath:'saved',[op]:{values:[{stringValue:data.id}]}}]},
        currentDocument:{exists:true}
      }]},silent);
      return {};
    }
    case 'record':
      if (!/^[0-9a-f]{24}$/.test(data.id)) throw Error();
      await api.post(path+':commit',{writes:[{
        update:{name:profile+'/views/'+data.id, fields:fields({id:data.id})},
        updateMask:{fieldPaths:['id']},
        updateTransforms:[{fieldPath:'viewedAt',setToServerValue:'REQUEST_TIME'},
                          {fieldPath:'count',increment:{integerValue:'1'}}]
      }]},silent);
      return {};
    case 'history': {
      const res=await api.get('/'+profile+'/views?pageSize=100&orderBy=viewedAt%20desc',silent);
      return (res.body.documents||[]).map(d=>({id:d.fields.id.stringValue,viewedAt:d.fields.viewedAt.timestampValue}));
    }
    default: throw Error();
  }
}
run(JSON.parse(fs.readFileSync(0,'utf8'))).then(value=>console.log(JSON.stringify({value})))
  .catch(e=>console.log(JSON.stringify({status:e.status||503})));
